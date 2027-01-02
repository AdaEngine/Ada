#if canImport(CStudioSystem)
import AdaScripting
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

/// One actor per plugin activation. A paused download retains a private stage
/// and a validator, never a partially published file or a reusable global URL.
actor EditorSystemHTTP {
    typealias Value = AdaScriptSystemValue
    typealias Failure = EditorSystemError
    typealias Endpoint = EditorSystemManifest.Endpoint
    typealias Transfer = EditorBoundedHTTPTransfer

    private struct Download {
        let writer: EditorSystemFiles.Writer
        var paused = false
        var validator: String?
        var total: Int64?
        var attempt: Task<Void, any Error>?
    }
    private var downloads: [UUID: Download] = [:]

    func execute(_ job: EditorSystemJob) async throws -> Value {
        if let target = job.arguments.first?.ticket {
            guard var download = downloads[target] else { throw Failure.expired }
            switch job.operation {
            case "network.pause":
                guard !download.paused, download.attempt != nil else { throw Failure.invalid }
                download.paused = true
                download.attempt?.cancel()
            case "network.resume":
                guard download.paused, download.attempt == nil else { throw Failure.invalid }
                download.paused = false
            default: throw Failure.denied
            }
            downloads[target] = download
            return .bool(true)
        }
        guard let endpoint = job.access.manifest.endpoints?.first(where: { $0.id == job.arguments.first?.string }),
              job.operation == "network." + endpoint.operation,
              let credential = job.arguments.last, credential == (endpoint.credential.map(Value.string) ?? .null),
              let url = URL(string: endpoint.url) else { throw Failure.denied }
        try endpoint.validate()
        let request = try Self.request(endpoint, url: url, job: job)
        try Task.checkCancellation()
        do {
            if endpoint.operation == "download" {
                return try await self.download(request, job: job)
            }
            let streaming = endpoint.operation == "streamJSON"
            let consumer: Transfer.ChunkConsumer?
            if streaming {
                consumer = { data in
                    for start in stride(from: 0, to: data.count, by: 65_536) {
                        try await job.emit(.data, .bytes(Data(data.dropFirst(start).prefix(65_536))))
                    }
                }
            } else {
                consumer = nil
            }
            let (body, _) = try await Transfer.load(
                request,
                configuration: Self.configuration(),
                maximumBytes: 2 * 1_024 * 1_024,
                followRedirects: false,
                consumer: consumer,
                responsePolicy: { response in
                    try Self.authorize(response, url: url, job: job)
                    guard (200...299).contains(response.statusCode), response.statusCode != 206 else { throw Failure.response }
                }
            )
            try Task.checkCancellation()
            if streaming {
                return .null
            }
            if endpoint.operation == "getBytes" {
                return .bytes(body)
            }
            guard let text = String(data: body, encoding: .utf8), !text.utf8.contains(0) else { throw Failure.encoding }
            if endpoint.operation == "getText" {
                return .string(text)
            }
            do { return try AdaScriptSystemJSON.parse(text) } catch { throw Failure.malformed }
        } catch let error as Failure {
            throw error
        } catch let error as URLError where error.code == .timedOut {
            throw Failure.timeout
        } catch {
            try Task.checkCancellation()
            throw Failure.transport
        }
    }

    private static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 180
        return config
    }

    private static func authorize(_ response: HTTPURLResponse, url: URL, job: EditorSystemJob) throws {
        guard response.url == url else { throw Failure.denied }
        // Never forward cookies, URL-bearing headers, credentials, server
        // diagnostics or an arbitrary value reflected by an endpoint.
        var headers: [String: String] = [:]
        if let type = response.mimeType, type.utf8.count <= 128,
           type.wholeMatch(of: /[a-zA-Z0-9.+_-]+\/[a-zA-Z0-9.+_-]+/) != nil {
            headers["content-type"] = type
        }
        for key in ["content-length", "retry-after"] {
            if let value = response.value(forHTTPHeaderField: key), let number = UInt64(value) {
                headers[key] = String(number)
            }
        }
        job.response.record(.init(status: response.statusCode, headers: headers))
        guard !(300...399).contains(response.statusCode) else { throw Failure.denied }
    }

    private static func request(_ endpoint: Endpoint, url: URL, job: EditorSystemJob) throws -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = endpoint.method
        request.httpShouldHandleCookies = false
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let key = endpoint.credential {
            guard !endpoint.isLocal, let binding = job.access.grant.selections[key] else { throw Failure.credential }
            request.setValue("Bearer " + (try bearer(binding)), forHTTPHeaderField: "Authorization")
        }
        if endpoint.method == "POST" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard let body = try? encoder.encode(job.arguments[1]), body.count <= 2 * 1_024 * 1_024 else { throw Failure.invalid }
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    // Only the chosen endpoint can refer to this local, user-selected secret.
    // The path, token and request headers never cross the VM boundary.
    private static func bearer(_ binding: EditorSystemGrant.Selection) throws -> String {
        let file = try binding.resolve()
        #if os(macOS)
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        #endif
        guard try EditorSystemGrant.fileIdentity(file) == binding.identity,
              let bytes = try? EditorStudioPluginManifest.readFile(file, limit: 8_192),
              let token = String(data: bytes, encoding: .ascii)?.trimmingCharacters(in: .newlines),
              token.wholeMatch(of: /[a-zA-Z0-9._~+\/\-]+=*/) != nil else { throw Failure.credential }
        return token
    }

    private func download(_ request: URLRequest, job: EditorSystemJob) async throws -> Value {
        guard downloads.count < 4 else { throw Failure.limit }
        guard let slot = job.arguments[1].string, let path = job.arguments[2].string, let url = request.url else { throw Failure.invalid }
        let target = try EditorSystemFiles.Location(job.access, slot: slot, path: path, requiring: [.write])
        try await target.canChange(job.access)
        let writer = try EditorSystemFiles.Writer(target)
        downloads[job.id] = Download(writer: writer)
        defer { downloads[job.id] = nil }
        let deadline = ContinuousClock.now.advanced(by: .seconds(300))
        for _ in 0..<32 {
            try await job.access.check()
            guard let state = downloads[job.id], ContinuousClock.now < deadline else { throw Failure.timeout }
            let offset = Int64(writer.size)
            let validator = state.validator
            let download = EditorStudioNetworkService.Download(url: url, id: job.id.uuidString, length: state.total)
            var outgoing = request
            if offset > 0 {
                guard let validator else { throw Failure.mismatch }
                outgoing.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
                outgoing.setValue(validator, forHTTPHeaderField: "If-Range")
            }
            let attempt = Task { [outgoing] in
                let headers = Mutex<(total: Int64?, validator: String?)>((nil, nil))
                _ = try await Transfer.load(
                    outgoing,
                    configuration: Self.configuration(),
                    maximumBytes: download.maximumBytes - Int(offset),
                    followRedirects: false,
                    consumer: { data in
                        let metadata = headers.withLock { $0 }
                        try await self.advance(job, data: data, total: metadata.total, validator: metadata.validator)
                    },
                    responsePolicy: { response in
                        try Self.authorize(response, url: url, job: job)
                        guard let bounds = try? EditorStudioNetworkService.responseRange(
                            response, offset: offset, validator: validator, download: download
                        ), bounds.0 == offset else { throw Failure.mismatch }
                        let tag = EditorStudioNetworkService.strongETag(response)
                        headers.withLock { $0 = (bounds.1, tag) }
                    }
                )
            }
            downloads[job.id]?.attempt = attempt
            let outcome = await withTaskCancellationHandler {
                await attempt.result
            } onCancel: {
                attempt.cancel()
            }
            downloads[job.id]?.attempt = nil
            try Task.checkCancellation()
            guard let current = downloads[job.id] else { throw Failure.expired }
            if current.paused {
                guard writer.size == 0 || current.validator != nil else { throw Failure.mismatch }
                try await job.emit(.paused, .integer(Int64(writer.size)))
                while downloads[job.id]?.paused == true {
                    guard ContinuousClock.now < deadline else { throw Failure.timeout }
                    try await Task.sleep(for: .milliseconds(50))
                }
                continue
            }
            try outcome.get()
            guard current.total.map({ $0 == Int64(writer.size) }) != false else { throw Failure.interrupted }
            try await target.canChange(job.access)
            return try writer.publish()
        }
        throw Failure.limit
    }

    private func advance(_ job: EditorSystemJob, data: Data, total: Int64?, validator: String?) async throws {
        guard var current = downloads[job.id], !current.paused, current.attempt?.isCancelled == false else { throw CancellationError() }
        try current.writer.append(data)
        current.total = total
        current.validator = validator
        downloads[job.id] = current
        let received = Int64(current.writer.size)
        if total != received {
            try await job.emit(.progress, .object(["received": .integer(received), "total": total.map(Value.integer) ?? .null]))
        }
    }
}
#endif
