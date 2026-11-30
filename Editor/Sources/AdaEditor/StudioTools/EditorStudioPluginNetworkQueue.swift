import AdaUIDescription
import Foundation

/// Executes detached plugin network operations after the AdaScript callback returned.
/// Results are delivered as events; the AdaScript VM is never held across I/O.
actor EditorStudioPluginNetworkQueue {
    typealias Handler = @MainActor @Sendable (Event) -> Void

    enum Status: String, Sendable {
        case queued, running, paused, completed, failed, cancelled

        var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
    }

    struct Event: Sendable {
        let job: UUID
        let sequence: Int64
        let kind: String
        let id: String
        let context: UIValue
        let status: Status
        var bytes: Int64?
        var total: Int64?
        var response: EditorCloudValue?
        var file: UUID?
        var image: Data?
        var error: String?
        /// The translatable form of `error`; the session localizes it before plugins see it.
        var message: EditorLocalizedMessage?

        /// The detached value passed to the plugin's `networkResult` callback.
        var value: UIValue {
            var fields: [String: UIValue] = [
                "job": .string(job.uuidString.lowercased()), "kind": .string(kind), "id": .string(id),
                "status": .string(status.rawValue), "context": context
            ]
            if let bytes {
                fields["bytes"] = .number(Double(bytes))
                fields["bytesText"] = .string(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            }
            if let total {
                fields["total"] = .number(Double(total))
                fields["totalText"] = .string(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
                if let bytes, total > 0 { fields["fraction"] = .number(min(1, Double(bytes) / Double(total))) }
            }
            if let file { fields["file"] = .string(file.uuidString.lowercased()) }
            if let error { fields["error"] = .string(error) }
            if let response, let data = try? JSONEncoder().encode(response), let value = try? JSONDecoder().decode(UIValue.self, from: data) {
                fields["response"] = value
            }
            return .object(fields)
        }
    }

    struct Snapshot: Sendable, Equatable {
        let status: Status
        let bytes: Int64?
        let total: Int64?
    }

    enum Request: Sendable {
        case json(URL, EditorStudioNetworkPolicy.Method, Data?, Bool, [String])
        case download(EditorStudioNetworkService.Download, Bool)
        case image(URL)
        case signIn(String?)
        case signOut
        case session
    }

    private struct Job: Sendable {
        let kind: String
        let id: String
        let context: UIValue
        let request: Request
        let handler: Handler
        let group: String
        var status: Status
        var bytes: Int64?
        var total: Int64?
        var task: Task<Void, Never>?
        var lastProgress: Int64 = -1
    }

    nonisolated let service: EditorStudioNetworkService
    private let credentials: EditorStudioPluginCredentials?
    private let openBrowser: @MainActor @Sendable (URL) -> Bool
    private var jobs: [UUID: Job] = [:]
    private var downloads: [String: UUID] = [:]
    private var sequence: Int64 = 0
    private var closed = false

    init(
        service: EditorStudioNetworkService,
        credentials: EditorStudioPluginCredentials? = nil,
        openBrowser: @escaping @MainActor @Sendable (URL) -> Bool = { _ in false }
    ) {
        self.service = service
        self.credentials = credentials
        self.openBrowser = openBrowser
    }

    /// Validates and enqueues one operation returned by a plugin callback.
    @discardableResult
    func submit(_ operation: UIValue, handler: @escaping Handler) async throws -> UUID {
        try service.requireAccess()
        prune()
        guard !closed, jobs.values.filter({ !$0.status.isTerminal }).count < 48 else { throw EditorStudioNetworkService.Failure.busy }
        guard case let .object(values) = operation, let kind = values["kind"]?.string else { throw EditorStudioNetworkService.Failure.invalidRequest }
        let id = values["id"]?.string ?? ""
        let context = values["context"] ?? .null
        guard id.utf8.count <= 128, (try? JSONEncoder().encode(context).count).map({ $0 <= 16_384 }) == true else {
            throw EditorStudioNetworkService.Failure.invalidRequest
        }
        switch kind {
        case "pause", "cancel":
            try await control(kind, id: id)
            return UUID()
        default:
            break
        }
        let request = try await request(kind, values)
        if case let .download(download, _) = request, let previous = downloads[download.id],
           let job = jobs[previous], !job.status.isTerminal, job.status != .paused {
            throw EditorStudioNetworkService.Failure.busy
        }
        if case let .download(download, _) = request, let previous = downloads[download.id], jobs[previous]?.status == .paused {
            // Resuming replaces the paused job so repeated pause/resume cycles do not hold queue slots.
            jobs.removeValue(forKey: previous)
        }
        let group = values["group"]?.string.map { String($0.prefix(64)) } ?? ""
        if kind == "json" || kind == "image" {
            // A newer query supersedes stale JSON and thumbnail work the plugin names.
            let superseded = Set((values["supersedes"]?.array?.compactMap(\.string) ?? []).prefix(8).map { String($0.prefix(64)) })
            supersede(superseded)
        }
        let job = UUID()
        jobs[job] = Job(kind: kind, id: id, context: context, request: request, handler: handler, group: group, status: .queued)
        if case let .download(download, _) = request { downloads[download.id] = job }
        jobs[job]?.task = Task { [weak self] in await self?.execute(job) }
        return job
    }

    private func supersede(_ groups: Set<String>) {
        guard !groups.isEmpty else {
            return
        }
        for (id, job) in jobs where !job.status.isTerminal && groups.contains(job.group) {
            switch job.request {
            case .json, .image:
                jobs[id]?.status = .cancelled
                job.task?.cancel()
            default:
                break
            }
        }
    }

    func snapshot(_ job: UUID) -> Snapshot? {
        jobs[job].map { Snapshot(status: $0.status, bytes: $0.bytes, total: $0.total) }
    }

    /// Project change, disablement or revocation: stop everything and drop callbacks.
    /// Downloads keep their verified partial data so a later session can resume them
    /// after revalidating the destination against the current rules.
    func close() async {
        guard !closed else {
            return
        }
        closed = true
        let tasks = jobs.values.compactMap(\.task)
        for (id, job) in jobs where !job.status.isTerminal {
            if case .download = job.request { jobs[id]?.status = .paused } else { jobs[id]?.status = .cancelled }
        }
        for task in tasks { task.cancel() }
        for task in tasks { await task.value }
    }

    private func control(_ kind: String, id: String) async throws {
        guard !id.isEmpty else { throw EditorStudioNetworkService.Failure.invalidRequest }
        guard let job = downloads[id], let current = jobs[job] else {
            if kind == "cancel" { try await service.discardPartial(id) }
            return
        }
        if kind == "pause" {
            guard !current.status.isTerminal, current.status != .paused else {
                return
            }
            jobs[job]?.status = .paused
        } else {
            guard !current.status.isTerminal else {
                return
            }
            let wasPaused = current.status == .paused
            jobs[job]?.status = .cancelled
            if wasPaused {
                try await service.discardPartial(id)
                await emit(job)
                return
            }
        }
        current.task?.cancel()
        await current.task?.value
    }

    private func execute(_ id: UUID) async {
        guard let job = jobs[id], !closed else {
            return
        }
        guard job.status == .queued else {
            // Paused or cancelled before it started: report that state once.
            if job.status == .cancelled, case let .download(download, _) = job.request { try? await service.discardPartial(download.id) }
            await emit(id)
            return
        }
        jobs[id]?.status = .running
        await emit(id)
        do {
            switch job.request {
            case let .json(url, method, body, authenticated, capture):
                let bearer = try await bearer(authenticated, url: url)
                var response = try await service.json(url, method: method, body: body, bearer: bearer)
                if !capture.isEmpty { response = try await service.captureURLs(in: response, fields: capture) }
                await finish(id, response: response)
            case let .download(download, authenticated):
                var request = download
                request.bearer = try await bearer(authenticated, url: download.url)
                let reference = try await service.download(request) { [weak self] bytes, total in
                    Task { await self?.progress(id, bytes: bytes, total: total) }
                }
                await finish(id, file: reference)
            case let .image(url):
                await finish(id, image: try await service.image(url))
            case let .signIn(code):
                guard let credentials else { throw EditorStudioNetworkService.Failure.invalidRequest }
                if let code {
                    let name = try await credentials.complete(pastedCode: code)
                    await finish(id, response: await sessionValue(name: name))
                } else {
                    guard let url = await credentials.signInURL else { throw EditorStudioNetworkService.Failure.invalidRequest }
                    let opened = await openBrowser(url)
                    await finish(id, response: ["opened": .bool(opened)])
                }
            case .signOut:
                guard let credentials else { throw EditorStudioNetworkService.Failure.invalidRequest }
                await credentials.signOut()
                await cancelAuthenticated()
                await finish(id, response: ["signedIn": .bool(false)])
            case .session:
                guard credentials != nil else { throw EditorStudioNetworkService.Failure.invalidRequest }
                await finish(id, response: await sessionValue(name: nil))
            }
        } catch is CancellationError {
            await finish(id)
        } catch {
            if Task.isCancelled {
                await finish(id)
            } else {
                await finish(id, error: String(error.localizedDescription.prefix(512)), message: .studio(error))
            }
        }
    }

    private func sessionValue(name: String?) async -> EditorCloudValue {
        guard let credentials else {
            return ["signedIn": .bool(false)]
        }
        let status = await credentials.status()
        var value: [String: EditorCloudValue] = ["signedIn": .bool(status.signedIn)]
        if status.signedIn { value["credential"] = .string(credentials.reference.uuidString.lowercased()) }
        if let display = name ?? status.name { value["name"] = .string(display) }
        return .object(value)
    }

    private func cancelAuthenticated() async {
        let selected = jobs.compactMap { id, job -> UUID? in
            switch job.request {
            case .json(_, _, _, true, _), .download(_, true): job.status.isTerminal ? nil : id
            default: nil
            }
        }
        for id in selected {
            jobs[id]?.status = .cancelled
            jobs[id]?.task?.cancel()
        }
    }

    private func bearer(_ authenticated: Bool, url: URL) async throws -> String? {
        guard authenticated else {
            return nil
        }
        guard let credentials else { throw EditorStudioNetworkService.Failure.invalidRequest }
        return try await credentials.bearer(credentials.reference, for: url)
    }

    private func progress(_ id: UUID, bytes: Int64, total: Int64?) async {
        guard !closed, jobs[id]?.status == .running, let previous = jobs[id]?.lastProgress, bytes > previous,
              total.map({ bytes <= $0 }) != false else { return }
        let step = max(65_536, (total ?? 0) / 100)
        guard previous < 0 || bytes - previous >= step || bytes == total else {
            return
        }
        jobs[id]?.lastProgress = bytes
        jobs[id]?.bytes = bytes
        jobs[id]?.total = total
        await emit(id)
    }

    private func finish(
        _ id: UUID,
        response: EditorCloudValue? = nil,
        file: UUID? = nil,
        image: Data? = nil,
        error: String? = nil,
        message: EditorLocalizedMessage? = nil
    ) async {
        guard let job = jobs[id] else {
            return
        }
        if job.status == .running || job.status == .queued {
            jobs[id]?.status = error == nil && !Task.isCancelled ? .completed : (error == nil ? .cancelled : .failed)
        }
        if jobs[id]?.status == .cancelled, case let .download(download, _) = job.request {
            try? await service.discardPartial(download.id)
        }
        if file != nil, let total = jobs[id]?.total { jobs[id]?.bytes = total }
        await emit(id, response: response, file: file, image: image, error: error, message: message)
    }

    private func emit(
        _ id: UUID,
        response: EditorCloudValue? = nil,
        file: UUID? = nil,
        image: Data? = nil,
        error: String? = nil,
        message: EditorLocalizedMessage? = nil
    ) async {
        guard !closed, let job = jobs[id] else {
            return
        }
        sequence += 1
        let event = Event(
            job: id,
            sequence: sequence,
            kind: job.kind,
            id: job.id,
            context: job.context,
            status: job.status,
            bytes: job.bytes,
            total: job.total,
            response: response,
            file: file,
            image: image,
            error: error,
            message: message
        )
        await job.handler(event)
    }

    private func request(_ kind: String, _ values: [String: UIValue]) async throws -> Request {
        let authenticated = values["credential"].map { $0 != .null && $0 != .string("") } ?? false
        if authenticated {
            guard let credentials, values["credential"]?.string == credentials.reference.uuidString.lowercased() else {
                throw EditorStudioNetworkService.Failure.invalidRequest
            }
        }
        switch kind {
        case "json":
            let url = try Self.url(values["url"]?.string, query: values["query"])
            let method: EditorStudioNetworkPolicy.Method = values["method"]?.string == "POST" ? .post : .get
            let body = try values["body"].flatMap { $0 == .null ? nil : try JSONEncoder().encode($0) }
            let capture = values["capture"]?.array?.compactMap(\.string) ?? []
            guard capture.count <= 16, Set(capture).count == capture.count, capture.allSatisfy({ (1...64).contains($0.utf8.count) }) else {
                throw EditorStudioNetworkService.Failure.invalidRequest
            }
            return .json(url, method, body, authenticated, capture)
        case "download":
            guard let id = values["id"]?.string, !id.isEmpty else { throw EditorStudioNetworkService.Failure.invalidRequest }
            let url = try await target(values)
            let options = values["options"]
            let download = EditorStudioNetworkService.Download(
                url: url,
                id: id,
                length: try Self.positive(options?.value(at: ["length"])).map(Int64.init),
                sha256: options?.value(at: ["sha256"])?.string,
                maximumBytes: try Self.positive(options?.value(at: ["maximumBytes"])) ?? 128 * 1_024 * 1_024
            )
            return .download(download, authenticated)
        case "image":
            return .image(try await target(values))
        case "signIn":
            return .signIn(nil)
        case "signInCode":
            guard let code = values["code"]?.string, !code.isEmpty else { throw EditorStudioNetworkService.Failure.invalidRequest }
            return .signIn(code)
        case "signOut":
            return .signOut
        case "session":
            return .session
        default:
            throw EditorStudioNetworkService.Failure.invalidRequest
        }
    }

    /// A target is either a plain approved URL or an opaque reference captured from an earlier response.
    private func target(_ values: [String: UIValue]) async throws -> URL {
        if let reference = values["reference"]?.string, !reference.isEmpty {
            guard let captured = UUID(uuidString: reference) else { throw EditorStudioNetworkService.Failure.invalidRequest }
            return try await service.capturedURL(captured)
        }
        return try Self.url(values["url"]?.string, query: nil)
    }

    private static func url(_ raw: String?, query: UIValue?) throws -> URL {
        guard let raw, raw.utf8.count <= 16_384, var components = URLComponents(string: raw), let url = components.url,
              EditorStudioPluginWorkbenchController.isPublicHTTPS(url) else {
            throw EditorStudioNetworkService.Failure.invalidRequest
        }
        guard let query, query != .null else {
            return url
        }
        guard case let .object(fields) = query, fields.count <= 32 else { throw EditorStudioNetworkService.Failure.invalidRequest }
        var items = components.queryItems ?? []
        for key in fields.keys.sorted() {
            let value: String
            switch fields[key] {
            case let .string(text): value = text
            case let .bool(flag): value = flag ? "1" : "0"
            case let .number(number) where number.isFinite && number.rounded() == number && abs(number) < 1e15: value = String(Int64(number))
            default: throw EditorStudioNetworkService.Failure.invalidRequest
            }
            guard (1...128).contains(key.utf8.count), value.utf8.count <= 4_096 else { throw EditorStudioNetworkService.Failure.invalidRequest }
            items.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = items
        guard let result = components.url, result.absoluteString.utf8.count <= 16_384 else { throw EditorStudioNetworkService.Failure.invalidRequest }
        return result
    }

    private static func positive(_ value: UIValue?) throws -> Int? {
        guard let value, value != .null else {
            return nil
        }
        guard let number = value.number, number.isFinite, number.rounded() == number, number >= 1, number <= 1e12 else {
            throw EditorStudioNetworkService.Failure.invalidRequest
        }
        return Int(number)
    }

    private func prune() {
        guard jobs.count >= 96 else {
            return
        }
        for (id, job) in jobs where job.status.isTerminal {
            jobs.removeValue(forKey: id)
            if case let .download(download, _) = job.request, downloads[download.id] == id { downloads.removeValue(forKey: download.id) }
        }
    }
}
