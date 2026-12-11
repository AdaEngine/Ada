#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization

/// Native transport for a plugin's approved requests and project-owned files.
actor EditorStudioNetworkService {
    typealias Policy = EditorStudioNetworkPolicy
    typealias Progress = @Sendable (Int64, Int64?) -> Void

    struct Download: Sendable {
        let url: URL
        let id: String
        var length: Int64?
        var sha256: String?
        var maximumBytes = 128 * 1024 * 1024
        var bearer: String?
    }

    enum Failure: LocalizedError {
        case invalidRequest, invalidResponse, invalidRange, invalidFile, busy, unavailable, limit
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .invalidRequest: "Invalid Studio plugin network request."
            case .invalidResponse: "The server returned an invalid response."
            case .invalidRange: "The server returned an invalid download range."
            case .invalidFile: "The downloaded file failed validation."
            case .busy: "This download is already running."
            case .unavailable: "The Studio plugin network request was interrupted."
            case .limit: "The Studio plugin network limit was exceeded."
            case let .http(status): "The server returned HTTP \(status)."
            }
        }
    }

    private struct Receipt: Codable, Sendable {
        let resource: String
        let digest: String?
        let validator: String?
        let total: Int64?
        let complete: Bool
        /// The plugin's logical transfer ID, used to report paused transfers after reopening.
        var id: String?
    }

    private let storage: EditorStudioPluginStorage
    private let access: EditorStudioPluginAccess
    private let policy: Policy
    private let configuration: URLSessionConfiguration
    private let userAgent: String?
    private var active: Set<String> = []
    private var files: [UUID: URL] = [:]
    private var captures: [UUID: URL] = [:]

    init(
        storage: EditorStudioPluginStorage,
        access: EditorStudioPluginAccess,
        policy: Policy,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.storage = storage
        self.access = access
        self.policy = policy
        userAgent = policy.authentication?.userAgent
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        self.configuration = configuration
    }

    func json(_ url: URL, method: Policy.Method = .get, body: Data? = nil, bearer: String? = nil) async throws -> EditorCloudValue {
        try access.require()
        try policy.authorize(url, method: method, operation: .json)
        guard method == .post || body == nil, (body?.count ?? 0) <= 65_536 else { throw Failure.invalidRequest }
        var request = request(url, method: method, bearer: bearer)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await transfer(request, operation: .json, maximumBytes: 2 * 1_024 * 1_024)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        let bodyValue: EditorCloudValue
        if (200...299).contains(http.statusCode), !data.isEmpty {
            guard let value = try? JSONDecoder().decode(EditorCloudValue.self, from: data) else { throw Failure.invalidResponse }
            bodyValue = value
        } else {
            bodyValue = .null
        }
        return ["status": .integer(Int64(http.statusCode)), "body": bodyValue]
    }

    func download(_ download: Download, progress: Progress? = nil) async throws -> UUID {
        try access.require()
        try policy.authorize(download.url, method: .get, operation: .download)
        let id = try Self.transferKey(download.id)
        let digest = download.sha256?.lowercased()
        guard (1...128 * 1_024 * 1_024).contains(download.maximumBytes),
              download.length.map({ $0 > 0 && $0 <= Int64(download.maximumBytes) }) != false,
              digest.map(Self.isDigest) != false else { throw Failure.invalidRequest }
        guard !active.contains(id), active.count < 4 else { throw Failure.busy }
        active.insert(id)
        defer { active.remove(id) }
        let directory = try directory(for: id, create: true)
        let receiptURL = directory.appendingPathComponent("receipt.json")
        let partial = directory.appendingPathComponent("partial")
        let output = directory.appendingPathComponent("complete")
        let resource = Self.resourceIdentity(download.url)
        let previous = try Self.readReceipt(receiptURL)
        if let previous, Self.matches(previous, resource: resource, digest: digest) && previous.complete,
           let size = try Self.fileSize(output), size == previous.total, size <= Int64(download.maximumBytes),
           download.length.map({ $0 == size }) != false {
            return try register(output)
        }
        let savedSize = try Self.fileSize(partial) ?? 0
        let resuming = previous.map { Self.matches($0, resource: resource, digest: digest) && !$0.complete && $0.validator != nil } == true
            && savedSize > 0 && savedSize < min(Int64(download.maximumBytes), previous?.total ?? Int64.max)
        let start = resuming ? savedSize : 0
        let validator = resuming ? previous?.validator : nil
        var request = request(download.url, method: .get, bearer: download.bearer)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let validator {
            request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
            request.setValue(validator, forHTTPHeaderField: "If-Range")
        }
        if try Self.fileSize(partial) == nil { try Data().write(to: partial, options: .withoutOverwriting) }
        let handle = try FileHandle(forWritingTo: partial)
        defer { try? handle.close() }
        let resumeState = Mutex<(offset: Int64, total: Int64?)>((start, nil))
        let receipt = try await transfer(
            request,
            operation: .download,
            maximumBytes: download.maximumBytes,
            output: handle,
            progress: { bytes, _ in
                let state = resumeState.withLock { $0 }
                progress?(state.offset + bytes, state.total)
            },
            responsePolicy: { response in
                let (offset, total) = try Self.responseRange(response, offset: start, validator: validator, download: download)
                let accepted = Receipt(resource: resource, digest: digest, validator: Self.strongETag(response), total: total, complete: false, id: download.id)
                if offset == 0 { try handle.truncate(atOffset: 0) }
                try handle.seek(toOffset: UInt64(offset))
                try Self.writeReceipt(accepted, to: receiptURL)
                resumeState.withLock { $0 = (offset, total) }
            }
        )
        guard let response = receipt.1 as? HTTPURLResponse, let size = try Self.fileSize(partial), size > 0,
              download.length.map({ $0 == size }) != false,
              resumeState.withLock({ $0.total.map { $0 == size } ?? true }) else { throw Failure.invalidFile }
        try handle.close()
        if let digest, try Self.hash(partial) != digest { throw Failure.invalidFile }
        try access.commit {
            if try Self.fileSize(output) != nil { try FileManager.default.removeItem(at: output) }
            try FileManager.default.moveItem(at: partial, to: output)
            let completed = Receipt(resource: resource, digest: digest, validator: Self.strongETag(response), total: size, complete: true, id: download.id)
            try Self.writeReceipt(completed, to: receiptURL)
        }
        return try register(output)
    }

    func file(_ reference: UUID) throws -> URL {
        try access.require()
        guard let file = files[reference], try Self.fileSize(file) != nil else { throw Failure.invalidFile }
        return file
    }

    nonisolated func requireAccess() throws {
        try access.require()
    }

    /// Replaces selected signed URLs with opaque, in-memory references before returning data to a plugin.
    func captureURLs(in response: EditorCloudValue, fields: [String]) throws -> EditorCloudValue {
        try access.require()
        let selected = Set(fields)
        var visited = 0
        func walk(_ value: EditorCloudValue, depth: Int) throws -> EditorCloudValue {
            visited += 1
            guard visited <= 16_384, depth <= 64 else { throw Failure.limit }
            switch value {
            case let .object(values):
                var result: [String: EditorCloudValue] = [:]
                result.reserveCapacity(values.count)
                for (key, value) in values {
                    if selected.contains(key) {
                        guard case let .string(raw) = value, let url = URL(string: raw),
                              EditorStudioPluginWorkbenchController.isPublicHTTPS(url), raw.utf8.count <= 16_384 else {
                            throw Failure.invalidResponse
                        }
                        try policy.authorize(url, method: .get, operation: .download)
                        guard captures.count < 512 else { throw Failure.limit }
                        let reference = UUID()
                        captures[reference] = url
                        result[key] = .string(reference.uuidString.lowercased())
                    } else {
                        result[key] = try walk(value, depth: depth + 1)
                    }
                }
                return .object(result)
            case let .array(values):
                return .array(try values.map { try walk($0, depth: depth + 1) })
            default:
                return value
            }
        }
        return try walk(response, depth: 0)
    }

    func capturedURL(_ reference: UUID) throws -> URL {
        try access.require()
        guard let url = captures[reference] else { throw Failure.invalidRequest }
        try policy.authorize(url, method: .get, operation: .download)
        return url
    }

    /// Interrupted transfers that can resume: logical ID, saved bytes and expected total.
    func pausedTransfers() throws -> [(id: String, bytes: Int64, total: Int64?)] {
        try access.require()
        let network = try storage.dataDirectory().appendingPathComponent("network", isDirectory: true)
        guard FileManager.default.fileExists(atPath: network.path) else {
            return []
        }
        var result: [(id: String, bytes: Int64, total: Int64?)] = []
        for folder in try FileManager.default.contentsOfDirectory(at: network, includingPropertiesForKeys: nil).prefix(256) {
            guard !active.contains(folder.lastPathComponent),
                  let receipt = try? Self.readReceipt(folder.appendingPathComponent("receipt.json")), !receipt.complete,
                  let id = receipt.id, (try? Self.transferKey(id)) == folder.lastPathComponent,
                  let bytes = try? Self.fileSize(folder.appendingPathComponent("partial")), bytes > 0 else { continue }
            result.append((id, bytes, receipt.total))
        }
        return result.sorted { $0.id < $1.id }
    }

    func discardPartial(_ id: String) throws {
        try access.require()
        let key = try Self.transferKey(id)
        guard !active.contains(key) else { throw Failure.busy }
        let folder = try directory(for: key, create: false)
        let partial = folder.appendingPathComponent("partial")
        if try Self.fileSize(partial) != nil { try FileManager.default.removeItem(at: partial) }
    }

    private func register(_ output: URL) throws -> UUID {
        try access.require()
        if let existing = files.first(where: { $0.value == output })?.key {
            return existing
        }
        guard files.count < 512 else { throw Failure.limit }
        let id = UUID()
        files[id] = output
        return id
    }

    private func transfer(
        _ request: URLRequest,
        operation: Policy.Operation,
        maximumBytes: Int,
        output: FileHandle? = nil,
        progress: Progress? = nil,
        responsePolicy: EditorBoundedHTTPTransfer.ResponsePolicy? = nil
    ) async throws -> (Data, URLResponse) {
        let policy = self.policy
        let access = self.access
        do {
            let result = try await EditorBoundedHTTPTransfer.load(
                request,
                configuration: configuration,
                maximumBytes: maximumBytes,
                output: output,
                progress: progress,
                responsePolicy: responsePolicy,
                redirectPolicy: { response, redirect in
                    try access.require()
                    return try Self.approvedRedirect(response, request: redirect, policy: policy, operation: operation)
                }
            )
            try Task.checkCancellation()
            try access.require()
            return result
        } catch let error as Policy.Failure {
            throw error
        } catch let error as Failure {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw Failure.unavailable
        }
    }

    nonisolated static func approvedRedirect(
        _ response: HTTPURLResponse, request: URLRequest, policy: Policy, operation: Policy.Operation
    ) throws -> URLRequest {
        guard let destination = request.url, let original = response.url,
              let method = request.httpMethod.flatMap(Policy.Method.init(rawValue:)) else { throw Failure.invalidRequest }
        try policy.authorize(destination, method: method, operation: operation)
        var approved = request
        if !Policy.sameOrigin(original, destination) {
            approved.setValue(nil, forHTTPHeaderField: "Authorization")
            approved.setValue(nil, forHTTPHeaderField: "Proxy-Authorization")
            approved.setValue(nil, forHTTPHeaderField: "Cookie")
            approved.httpShouldHandleCookies = false
        }
        return approved
    }

    /// Fetches a small image (thumbnails) into memory under the download rules.
    func image(_ url: URL) async throws -> Data {
        try access.require()
        try policy.authorize(url, method: .get, operation: .download)
        let (data, response) = try await transfer(request(url, method: .get, bearer: nil), operation: .download, maximumBytes: 2_000_000)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty else { throw Failure.invalidResponse }
        return data
    }

    private func request(_ url: URL, method: Policy.Method, bearer: String?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpShouldHandleCookies = false
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        if let bearer { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        return request
    }

    private static func responseRange(
        _ response: HTTPURLResponse, offset: Int64, validator: String?, download: Download
    ) throws -> (Int64, Int64?) {
        guard (200...299).contains(response.statusCode) else { throw Failure.http(response.statusCode) }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased()
        guard encoding == nil || encoding == "identity" else { throw Failure.invalidResponse }
        let length = response.expectedContentLength >= 0 ? response.expectedContentLength : nil
        if response.statusCode == 200 {
            guard (length ?? 0) <= Int64(download.maximumBytes),
                  download.length == nil || length == nil || download.length == length else { throw Failure.invalidFile }
            return (0, download.length ?? length)
        }
        guard response.statusCode == 206, offset > 0, validator == strongETag(response),
              let header = response.value(forHTTPHeaderField: "Content-Range"), header.hasPrefix("bytes ") else { throw Failure.invalidRange }
        let fields = header.dropFirst(6).split(whereSeparator: { $0 == "-" || $0 == "/" })
        guard fields.count == 3, let start = Int64(fields[0]), let end = Int64(fields[1]), let total = Int64(fields[2]),
              start == offset, total > start, total <= Int64(download.maximumBytes), end == total - 1,
              length == nil || length == total - start, download.length == nil || total == download.length else { throw Failure.invalidRange }
        return (offset, total)
    }

    private static func strongETag(_ response: HTTPURLResponse) -> String? {
        let value = response.value(forHTTPHeaderField: "ETag")
        guard let value, value.utf8.count <= 512, value.first == "\"", value.last == "\"" else {
            return nil
        }
        return value
    }

    private static func matches(_ receipt: Receipt, resource: String, digest: String?) -> Bool {
        receipt.digest == digest && (receipt.resource == resource || digest != nil)
    }

    private static func resourceIdentity(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        return hex(SHA256.hash(data: Data((parts?.string ?? "").utf8)))
    }

    private static func transferKey(_ id: String) throws -> String {
        guard (1...128).contains(id.utf8.count), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }) else {
            throw Failure.invalidRequest
        }
        return hex(SHA256.hash(data: Data(id.utf8)))
    }

    private static func isDigest(_ digest: String) -> Bool {
        digest.utf8.count == 64 && digest.allSatisfy { "0123456789abcdef".contains($0) }
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func hash(_ file: URL) throws -> String {
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        var digest = SHA256()
        while let chunk = try reader.read(upToCount: 65_536), !chunk.isEmpty {
            try Task.checkCancellation()
            digest.update(data: chunk)
        }
        return hex(digest.finalize())
    }

    private func directory(for id: String, create: Bool) throws -> URL {
        let network = try storage.dataDirectory().appendingPathComponent("network", isDirectory: true)
        let folder = network.appendingPathComponent(id, isDirectory: true)
        guard folder.resolvingSymlinksInPath().pathComponents == folder.pathComponents else { throw Failure.invalidFile }
        if create { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        return folder
    }

    private static func fileSize(_ path: URL) throws -> Int64? {
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path.path)) == nil else { throw Failure.invalidFile }
        guard FileManager.default.fileExists(atPath: path.path) else {
            return nil
        }
        var current = path
        // The same URL can be queried before a resumed transfer and after it appends bytes.
        current.removeCachedResourceValue(forKey: .fileSizeKey)
        let values = try current.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let bytes = values.fileSize else { throw Failure.invalidFile }
        return Int64(bytes)
    }

    private static func readReceipt(_ path: URL) throws -> Receipt? {
        guard let size = try fileSize(path) else {
            return nil
        }
        guard size <= 2048 else { throw Failure.invalidFile }
        return try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: path))
    }

    private static func writeReceipt(_ receipt: Receipt, to url: URL) throws {
        _ = try fileSize(url)
        try JSONEncoder().encode(receipt).write(to: url, options: .atomic)
    }
}
