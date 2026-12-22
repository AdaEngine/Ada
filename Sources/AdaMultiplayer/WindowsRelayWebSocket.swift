#if os(Windows)
import CWindowsWebSocket
import Dispatch
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Swift Foundation's libcurl socket can split or fail on messages larger than
/// its read buffer. WinHTTP keeps the editor protocol's full-size messages intact.
/// Each queue owns one side of the socket. The C wrapper synchronizes cancellation
/// with the native calls and retains their buffers until completion.
final class WindowsRelayWebSocket: @unchecked Sendable {
    private struct Failure: Error {
        var code: UInt32
    }

    private let handle: OpaquePointer
    private let receiveQueue = DispatchQueue(label: "org.adaengine.relay.receive")
    private let sendQueue = DispatchQueue(label: "org.adaengine.relay.send")
    private static let maximumMessageBytes = 512 * 1024

    private init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        ada_web_socket_destroy(handle)
    }

    static func connect(to url: URL) async throws -> WindowsRelayWebSocket {
        guard let host = url.host, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              let port = UInt16(exactly: url.port ?? (url.scheme == "wss" ? 443 : 80)), port != 0 else {
            throw MultiplayerError.invalidPayload
        }
        let secure = url.scheme == "wss"
        let path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        let target = path + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var error: UInt32 = 0
                let handle = host.withCString(encodedAs: UTF16.self) { hostname in
                    target.withCString(encodedAs: UTF16.self) { requestTarget in
                        ada_web_socket_open(hostname, port, requestTarget, secure, &error)
                    }
                }
                if let handle {
                    continuation.resume(returning: Self(handle: handle))
                } else {
                    continuation.resume(throwing: Failure(code: error))
                }
            }
        }
    }

    func send(_ message: URLSessionWebSocketTask.Message) async throws {
        let data: Data
        let text: Bool
        switch message {
        case let .string(value):
            data = Data(value.utf8)
            text = true
        case let .data(value):
            data = value
            text = false
        @unknown default:
            throw MultiplayerError.invalidPayload
        }
        guard let count = UInt32(exactly: data.count) else {
            throw MultiplayerError.invalidPayload
        }
        try await performIO {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                sendQueue.async {
                    let result = data.withUnsafeBytes { bytes in
                        ada_web_socket_send(self.handle, bytes.baseAddress, count, text)
                    }
                    if result == 0 {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: Failure(code: result))
                    }
                }
            }
        }
    }

    func receive() async throws -> URLSessionWebSocketTask.Message {
        try await performIO {
            try await withCheckedThrowingContinuation { continuation in
                receiveQueue.async {
                    continuation.resume(with: Result { try self.readMessage() })
                }
            }
        }
    }

    func cancel() {
        ada_web_socket_cancel(handle)
    }

    private func performIO<Value: Sendable>(_ operation: () async throws -> Value) async throws -> Value {
        do {
            let value = try await withTaskCancellationHandler(operation: operation) { self.cancel() }
            try Task.checkCancellation()
            return value
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    private func readMessage() throws -> URLSessionWebSocketTask.Message {
        let capacity = 16 * 1024
        var buffer = [UInt8](repeating: 0, count: capacity)
        var message = Data()
        while true {
            var count: UInt32 = 0
            var kind = AdaWebSocketBinaryMessage
            let result = buffer.withUnsafeMutableBytes { bytes in
                ada_web_socket_receive(handle, bytes.baseAddress, UInt32(capacity), &count, &kind)
            }
            guard result == 0 else {
                throw Failure(code: result)
            }
            guard kind != AdaWebSocketCloseMessage else {
                throw MultiplayerError.notConnected
            }
            guard count <= capacity, message.count + Int(count) <= Self.maximumMessageBytes else {
                throw MultiplayerError.invalidPayload
            }
            message.append(contentsOf: buffer.prefix(Int(count)))
            switch kind {
            case AdaWebSocketBinaryMessage:
                return .data(message)
            case AdaWebSocketTextMessage:
                guard let text = String(data: message, encoding: .utf8) else {
                    throw MultiplayerError.invalidPayload
                }
                return .string(text)
            case AdaWebSocketBinaryFragment, AdaWebSocketTextFragment:
                continue
            default:
                throw MultiplayerError.invalidPayload
            }
        }
    }
}
#endif
