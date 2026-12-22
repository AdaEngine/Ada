import AdaUIDescription
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Studio plugin network queue", .serialized)
struct EditorStudioPluginNetworkQueueTests {
    @Test func returnsJobAndDeliversDetachedCompletion() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        QueueFixtureProtocol.reset(.json)
        let events = NetworkEventLog()
        let job = try await fixture.queue.submit(.object([
            "kind": .string("json"), "url": .string("https://fixture.invalid/v1/listings"),
            "query": .object(["q": .string("bench"), "count": .number(24)]), "context": .object(["page": .number(1)])
        ])) { event in events.withLock { $0.append(event) } }
        try await fixture.waitForTerminal(job, events: events)
        let completed = try #require(events.withLock { $0.last })
        #expect(completed.status == .completed)
        #expect(completed.context == .object(["page": .number(1)]))
        #expect(completed.value.value(at: ["response", "status"]) == .number(200))
        #expect(completed.value.value(at: ["response", "body", "assets"]) == .array([]))
        #expect(QueueFixtureProtocol.urls().last?.query == "count=24&q=bench")
    }

    @Test func pausePreservesPartialAndResumeContinuesWithRange() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        QueueFixtureProtocol.reset(.stallAfterHalf)
        let events = NetworkEventLog()
        let download: UIValue = .object([
            "kind": .string("download"), "url": .string("https://fixture.invalid/assets/model.glb"), "id": .string("model"),
            "options": .object(["length": .number(8)])
        ])
        let first = try await fixture.queue.submit(download) { event in events.withLock { $0.append(event) } }
        try await fixture.waitForBytes(4, in: first)
        try await fixture.queue.submit(.object(["kind": .string("pause"), "id": .string("model")])) { _ in }
        #expect(await fixture.queue.snapshot(first)?.status == .paused)
        QueueFixtureProtocol.reset(.resume)
        let second = try await fixture.queue.submit(download) { event in events.withLock { $0.append(event) } }
        try await fixture.waitForTerminal(second, events: events)
        let completed = try #require(events.withLock { $0.last })
        #expect(completed.status == .completed)
        #expect(completed.file != nil)
        #expect(QueueFixtureProtocol.ranges() == ["bytes=4-"])
        let file = try await fixture.queue.service.file(try #require(completed.file))
        #expect(try Data(contentsOf: file) == Data([0, 1, 2, 3, 4, 5, 6, 7]))
    }

    @Test func cancelDiscardsPartialAndCloseInvalidatesCallbacks() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        QueueFixtureProtocol.reset(.stallAfterHalf)
        let events = NetworkEventLog()
        let download: UIValue = .object([
            "kind": .string("download"), "url": .string("https://fixture.invalid/assets/model.glb"), "id": .string("model")
        ])
        let job = try await fixture.queue.submit(download) { event in events.withLock { $0.append(event) } }
        try await QueueFixtureProtocol.waitForStall()
        try await fixture.queue.submit(.object(["kind": .string("cancel"), "id": .string("model")])) { _ in }
        #expect(await fixture.queue.snapshot(job)?.status == .cancelled)
        let partial = fixture.storage.appendingPathComponent("network")
        let leftovers = (FileManager.default.enumerator(at: partial, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.lastPathComponent == "partial" }
        #expect(leftovers.isEmpty)
        QueueFixtureProtocol.reset(.stallAfterHalf)
        let delivered = events.withLock { $0.count }
        _ = try await fixture.queue.submit(download) { event in events.withLock { $0.append(event) } }
        try await QueueFixtureProtocol.waitForStall()
        await fixture.queue.close()
        fixture.access.retire()
        #expect(events.withLock { $0 }.dropFirst(delivered).allSatisfy { $0.status != .completed })
        await #expect(throws: (any Error).self) {
            try await fixture.queue.submit(download) { _ in }
        }
    }

    @Test func resumingAPausedDownloadReleasesItsQueueSlotAndEarlyPauseReportsState() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        let download: UIValue = .object([
            "kind": .string("download"), "url": .string("https://fixture.invalid/assets/model.glb"), "id": .string("model")
        ])
        var paused: [UUID] = []
        for _ in 0..<3 {
            QueueFixtureProtocol.reset(.stallAfterHalf)
            paused.append(try await fixture.queue.submit(download) { _ in })
            try await QueueFixtureProtocol.waitForStall()
            try await fixture.queue.submit(.object(["kind": .string("pause"), "id": .string("model")])) { _ in }
        }
        // Only the latest paused job is kept; earlier ones were replaced on resume.
        #expect(await fixture.queue.snapshot(paused[0]) == nil)
        #expect(await fixture.queue.snapshot(paused[1]) == nil)
        #expect(await fixture.queue.snapshot(paused[2])?.status == .paused)

        let events = NetworkEventLog()
        QueueFixtureProtocol.reset(.stallAfterHalf)
        let early = try await fixture.queue.submit(.object([
            "kind": .string("download"), "url": .string("https://fixture.invalid/assets/other.glb"), "id": .string("other")
        ])) { event in events.withLock { $0.append(event) } }
        try await fixture.queue.submit(.object(["kind": .string("pause"), "id": .string("other")])) { _ in }
        #expect(await fixture.queue.snapshot(early)?.status == .paused)
        for _ in 0..<200 where events.withLock({ $0.last?.status }) != .paused { try await Task.sleep(for: .milliseconds(10)) }
        #expect(events.withLock { $0.last?.status } == .paused)
    }

    @Test func newerQueryCancelsStaleJSONInTheNamedGroups() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        QueueFixtureProtocol.reset(.stallAfterHalf)
        let events = NetworkEventLog()
        let stale = try await fixture.queue.submit(.object([
            "kind": .string("json"), "url": .string("https://fixture.invalid/v1/search"), "group": .string("search"),
            "supersedes": .array([.string("search")])
        ])) { event in events.withLock { $0.append(event) } }
        try await QueueFixtureProtocol.waitForStall()
        let unrelated = try await fixture.queue.submit(.object([
            "kind": .string("json"), "url": .string("https://fixture.invalid/v1/other"), "group": .string("other")
        ])) { _ in }
        QueueFixtureProtocol.reset(.json)
        let fresh = try await fixture.queue.submit(.object([
            "kind": .string("json"), "url": .string("https://fixture.invalid/v1/search"), "group": .string("search"),
            "supersedes": .array([.string("search")])
        ])) { event in events.withLock { $0.append(event) } }
        try await fixture.waitForTerminal(fresh, events: events)
        #expect(await fixture.queue.snapshot(stale)?.status == .cancelled)
        #expect(await fixture.queue.snapshot(unrelated)?.status != .cancelled)
        await fixture.queue.close()
    }

    @Test func deniedDestinationFailsBeforeIO() async throws {
        let fixture = try QueueFixture()
        defer { fixture.remove() }
        QueueFixtureProtocol.reset(.json)
        let events = NetworkEventLog()
        let job = try await fixture.queue.submit(.object([
            "kind": .string("json"), "url": .string("https://other.invalid/v1/listings")
        ])) { event in events.withLock { $0.append(event) } }
        try await fixture.waitForTerminal(job, events: events)
        #expect(events.withLock { $0.last?.status } == .failed)
        #expect(events.withLock { $0.last?.error }?.contains("other.invalid") == true)
        #expect(QueueFixtureProtocol.urls().isEmpty)
    }

    @Test func credentialAttachesOnlyToBoundOriginAndSignOutClearsSession() async throws {
        let secrets = Mutex<[String: Data]>([:])
        let store = EditorStudioPluginSecretStore(
            read: { key in secrets.withLock { $0[key] } },
            write: { data, key in secrets.withLock { $0[key] = data } },
            delete: { key in _ = secrets.withLock { $0.removeValue(forKey: key) } }
        )
        let clientToken = "launcher-fixture-value"
        let fields: [String: Any] = [
            "id": "fixture", "title": "Fixture", "signIn": "https://login.fixture.invalid/start?x=1",
            "token": "https://auth.fixture.invalid/token", "clientID": "client", "clientSecret": clientToken,
            "parameters": ["token_type": "eg1"], "codeField": "authorizationCode", "origins": ["https://fixture.invalid"]
        ]
        let provider = try JSONDecoder().decode(
            EditorStudioPluginAuthProvider.self,
            from: JSONSerialization.data(withJSONObject: fields)
        )
        try provider.validate()
        let sent = Mutex<URLRequest?>(nil)
        let credentials = EditorStudioPluginCredentials(plugin: "studio.network-fixture", provider: provider, store: store) { request in
            sent.withLock { $0 = request }
            let body = Data(#"{"access_token":"token-1","refresh_token":"refresh","expires_at":"2099-01-01T00:00:00.000Z","displayName":"Ada"}"#.utf8)
            let url = try #require(request.url)
            return (body, try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }
        #expect(provider.authorizationCode(from: #"{"redirectUrl":"x","authorizationCode":"abcdef0123456789"}"#) == "abcdef0123456789")
        #expect(provider.authorizationCode(from: "bad code!") == nil)
        let name = try await credentials.complete(pastedCode: "abcdef0123456789")
        #expect(name == "Ada")
        let request = try #require(sent.withLock { $0 })
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic " + Data(("client:" + clientToken).utf8).base64EncodedString())
        #expect(String(data: request.httpBody ?? Data(), encoding: .utf8) == "code=abcdef0123456789&grant_type=authorization_code&token_type=eg1")
        let bound = try #require(URL(string: "https://fixture.invalid/p/file"))
        #expect(try await credentials.bearer(credentials.reference, for: bound) == "token-1")
        await #expect(throws: (any Error).self) {
            _ = try await credentials.bearer(credentials.reference, for: try #require(URL(string: "https://cdn.fixture.invalid/file")))
        }
        await #expect(throws: (any Error).self) {
            _ = try await credentials.bearer(UUID(), for: try #require(URL(string: "https://fixture.invalid/p/file")))
        }
        #expect(secrets.withLock { $0.values.contains { String(data: $0, encoding: .utf8)?.contains("token-1") == true } })
        await credentials.signOut()
        #expect(secrets.withLock { $0.isEmpty })
        #expect(await credentials.status().signedIn == false)
    }
}

private struct QueueFixture {
    let root: URL
    let storage: URL
    let access = EditorStudioPluginAccess()
    let queue: EditorStudioPluginNetworkQueue

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioNetworkQueue-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [QueueFixtureProtocol.self]
        let pluginStorage = try EditorStudioPluginStorage(project: root, plugin: "studio.network-fixture")
        storage = pluginStorage.directory
        let rules = Data(#"""
        {"rules": [{"url": "https://fixture.invalid/v1/**", "methods": ["GET"], "operations": ["json"]},
                   {"url": "https://fixture.invalid/assets/**", "methods": ["GET"], "operations": ["download"]}]}
        """#.utf8)
        let policy = try JSONDecoder().decode(EditorStudioNetworkPolicy.self, from: rules)
        let service = EditorStudioNetworkService(storage: pluginStorage, access: access, policy: policy, configuration: configuration)
        queue = EditorStudioPluginNetworkQueue(service: service)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    func waitForBytes(_ count: Int64, in job: UUID) async throws {
        for _ in 0..<500 {
            if let bytes = await queue.snapshot(job)?.bytes, bytes >= count {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try #require(await queue.snapshot(job)?.bytes == count)
    }

    /// Waits for the job to finish and, when given, for its terminal event to reach the main-actor handler.
    func waitForTerminal(_ job: UUID, events: NetworkEventLog? = nil) async throws {
        for _ in 0..<500 {
            let delivered = events.map { log in log.withLock { $0.last?.status.isTerminal == true } } ?? true
            if let status = await queue.snapshot(job)?.status, status.isTerminal, delivered {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Network job did not finish")
    }
}

private final class QueueFixtureProtocol: URLProtocol {
    enum Mode: Sendable { case json, stallAfterHalf, resume }

    private struct State: Sendable {
        var mode = Mode.json
        var urls: [URL] = []
        var ranges: [String?] = []
        var stalled = false
    }

    private static let state = Mutex(State())

    static func reset(_ mode: Mode) { state.withLock { $0 = State(mode: mode) } }
    static func urls() -> [URL] { state.withLock { $0.urls } }
    static func ranges() -> [String?] { state.withLock { $0.ranges } }

    static func waitForStall() async throws {
        for _ in 0..<500 {
            if state.withLock({ $0.stalled }) {
                try await Task.sleep(for: .milliseconds(20))
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The fixture transfer did not start")
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            return
        }
        let range = request.value(forHTTPHeaderField: "Range")
        let mode = Self.state.withLock { state in
            state.urls.append(url)
            state.ranges.append(range)
            return state.mode
        }
        switch mode {
        case .json:
            respond(url, status: 200, headers: ["Content-Type": "application/json"], body: Data(#"{"assets":[]}"#.utf8), finish: true)
        case .stallAfterHalf:
            respond(url, status: 200, headers: ["Content-Type": "application/octet-stream", "Content-Length": "8", "ETag": "\"model-v1\""], body: Data([0, 1, 2, 3]), finish: false)
            Self.state.withLock { $0.stalled = true }
        case .resume:
            let headers = ["Content-Type": "application/octet-stream", "Content-Length": "4", "Content-Range": "bytes 4-7/8", "ETag": "\"model-v1\""]
            respond(url, status: 206, headers: headers, body: Data([4, 5, 6, 7]), finish: true)
        }
    }

    private func respond(_ url: URL, status: Int, headers: [String: String], body: Data, finish: Bool) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        if finish { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() {}
}

/// Collects queue events delivered on the main actor for later inspection.
final class NetworkEventLog: Sendable {
    private let storage = Mutex<[EditorStudioPluginNetworkQueue.Event]>([])

    func withLock<T: Sendable>(_ body: (inout [EditorStudioPluginNetworkQueue.Event]) -> T) -> T {
        storage.withLock { body(&$0) }
    }
}
