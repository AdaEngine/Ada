import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

/// Streams bounded HTTP bodies. The mutex synchronizes cancellation from the calling task.
final class EditorBoundedHTTPTransfer: NSObject, URLSessionDataDelegate, Sendable {
    typealias ResponsePolicy = @Sendable (HTTPURLResponse) throws -> Void
    typealias RedirectPolicy = @Sendable (HTTPURLResponse, URLRequest) throws -> URLRequest

    private struct State: Sendable {
        var continuation: CheckedContinuation<(Data, URLResponse), any Error>?
        var session: URLSession?
        var task: URLSessionDataTask?
        var response: URLResponse?
        var data = Data()
        var receivedBytes = 0
        var cancelled = false
        var failure: (any Error)?
    }

    private let state = Mutex(State())
    private let maximumBytes: Int
    private let followRedirects: Bool
    private let responsePolicy: ResponsePolicy?
    private let redirectPolicy: RedirectPolicy?
    private let output: FileHandle?
    private let progress: (@Sendable (Int64, Int64?) -> Void)?

    private init(
        maximumBytes: Int,
        followRedirects: Bool,
        output: FileHandle?,
        progress: (@Sendable (Int64, Int64?) -> Void)?,
        responsePolicy: ResponsePolicy?,
        redirectPolicy: RedirectPolicy?
    ) {
        self.maximumBytes = maximumBytes
        self.followRedirects = followRedirects
        self.responsePolicy = responsePolicy
        self.redirectPolicy = redirectPolicy
        self.output = output
        self.progress = progress
    }

    static func load(
        _ request: URLRequest,
        configuration: URLSessionConfiguration,
        maximumBytes: Int,
        followRedirects: Bool = true,
        output: FileHandle? = nil,
        progress: (@Sendable (Int64, Int64?) -> Void)? = nil,
        responsePolicy: ResponsePolicy? = nil,
        redirectPolicy: RedirectPolicy? = nil
    ) async throws -> (Data, URLResponse) {
        let transfer = EditorBoundedHTTPTransfer(
            maximumBytes: maximumBytes,
            followRedirects: followRedirects,
            output: output,
            progress: progress,
            responsePolicy: responsePolicy,
            redirectPolicy: redirectPolicy
        )
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let session = URLSession(configuration: configuration, delegate: transfer, delegateQueue: nil)
                let task = session.dataTask(with: request)
                let cancelled = transfer.state.withLock { state in
                    guard !state.cancelled else {
                        return true
                    }
                    state.continuation = continuation
                    state.session = session
                    state.task = task
                    return false
                }
                if cancelled {
                    session.invalidateAndCancel()
                    continuation.resume(throwing: CancellationError())
                } else {
                    task.resume()
                }
            }
        } onCancel: {
            transfer.cancel()
        }
    }

    private func cancel() {
        let task = state.withLock { state in
            state.cancelled = true
            return state.task
        }
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let allowed = state.withLock { state in
            guard !state.cancelled, state.failure == nil else {
                return false
            }
            do {
                if let responsePolicy {
                    guard let http = response as? HTTPURLResponse else { throw EditorWebToolError("Missing HTTP response.") }
                    try responsePolicy(http)
                }
            } catch {
                state.failure = error
                return false
            }
            state.response = response
            // Content-Length measures the encoded transfer. Compressed small files
            // can be larger on the wire; didReceive(data:) bounds the decoded body.
            let encoding = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Encoding")?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "identity"
            guard (!encoding.isEmpty && encoding != "identity") || response.expectedContentLength <= Int64(maximumBytes) else {
                state.failure = EditorWebToolError("Response exceeds the \(maximumBytes)-byte limit.")
                return false
            }
            return !state.cancelled
        }
        completionHandler(allowed ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let update: (Int64, Int64?)? = state.withLock { state in
            guard state.failure == nil, !state.cancelled else {
                return nil
            }
            guard data.count <= maximumBytes - state.receivedBytes else {
                state.failure = EditorWebToolError("Response exceeds the \(maximumBytes)-byte limit.")
                return nil
            }
            do {
                if let output { try output.write(contentsOf: data) } else { state.data.append(data) }
                state.receivedBytes += data.count
                let total = state.response?.expectedContentLength
                return (Int64(state.receivedBytes), total.flatMap { $0 > 0 ? $0 : nil })
            } catch {
                state.failure = error
                return nil
            }
        }
        if let update { progress?(update.0, update.1) } else { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let completion = state.withLock { state -> (CheckedContinuation<(Data, URLResponse), any Error>?, Result<(Data, URLResponse), any Error>) in
            defer {
                state.continuation = nil
                state.session = nil
                state.task = nil
            }
            if let failure = state.failure ?? (state.cancelled ? CancellationError() : error) {
                return (state.continuation, .failure(failure))
            }
            guard let response = state.response else {
                return (state.continuation, .failure(EditorWebToolError("Missing HTTP response.")))
            }
            return (state.continuation, .success((state.data, response)))
        }
        session.finishTasksAndInvalidate()
        completion.0?.resume(with: completion.1)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard followRedirects else {
            completionHandler(nil)
            return
        }
        do {
            completionHandler(try redirectPolicy?(response, request) ?? request)
        } catch {
            state.withLock { $0.failure = error }
            completionHandler(nil)
        }
    }
}
