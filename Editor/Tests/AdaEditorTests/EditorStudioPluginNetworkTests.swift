import AdaAssets
import AdaScriptCompilerCore
import AdaScripting
import AdaUIDescription
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Studio plugin network policy")
struct EditorStudioPluginNetworkTests {
    @Test func rejectsUnsafeManifestPatterns() {
        for pattern in ["http://catalog.example.com/**", "https://*.github.io/**", "https://api.example.com/../**", "https://a*bc.example.com/**"] {
            let data = Data("""
            {"version":2,"id":"studio.network-fixture","workbench":"Sources/Panel.ui","actions":[],
             "network":{"rules":[{"url":"\(pattern)","methods":["GET"],"operations":["json"]}]}}
            """.utf8)
            #expect(throws: (any Error).self) { try EditorStudioPluginManifest.decode(data) }
        }
    }

    @Test @MainActor
    func controllerReturnsDetachedNetworkOperation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioNetworkController-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let controller: EditorStudioPluginWorkbenchController
        do {
            controller = try makeController(root: root)
        } catch {
            #expect(Bool(false), "The Studio plugin controller could not be created: \(error)")
            return
        }
        let result = try controller.call("fetch", .object([:]))
        guard case let .object(operation) = result else {
            Issue.record("The controller did not return a network operation")
            return
        }
        #expect(operation["kind"]?.string == "download")
        #expect(operation["url"]?.string == "https://fixture.invalid/assets/model.glb")
        #expect(operation["id"]?.string == "fixture-model")
        #expect(throws: (any Error).self) { _ = try controller.callForAI("fetch", .object([:])) }
    }

    @MainActor
    private func makeController(root: URL) throws -> EditorStudioPluginWorkbenchController {
        let plugin = EditorStudioCollectionFixture.id
        let target = root.appendingPathComponent("Tools/\(plugin)", isDirectory: true)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: EditorStudioCollectionFixture.directory, to: target)
        let sourceURL = target.appendingPathComponent("Sources/Tool.ada")
        var source = try String(contentsOf: sourceURL, encoding: .utf8)
        source = source.replacingOccurrences(of: "api: 3", with: "api: 4")
            .replacingOccurrences(
                of: "permissions: [\"editor.plugins.library\"]",
                with: "permissions: [\"editor.plugins.library\", \"network\"]"
            )
            .replacingOccurrences(of: "func identify(request)", with: "func identify(editor, request)")
            .replacingOccurrences(of: "func filter_assets(request)", with: "func filter_assets(editor, request)")
            .replacingOccurrences(of: "func attachment(request)", with: "func attachment(editor, request)")
        let closingBrace = try #require(source.range(of: "\n}", options: .backwards))
        source.replaceSubrange(closingBrace, with: """

                func fetch(editor, request) {
                    return editor.network.download("https://fixture.invalid/assets/model.glb", "fixture-model", ["maximumBytes": 1048576]);
                }

                func networkResult(editor, result) { return null; }
            }
            """)
        try source.write(to: sourceURL, atomically: true, encoding: .utf8)
        let manifestURL = target.appendingPathComponent("plugin.json")
        var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["network"] = try JSONSerialization.jsonObject(with: Data(#"""
        {"rules": [{"url": "https://fixture.invalid/assets/**", "methods": ["GET"], "operations": ["download"]}]}
        """#.utf8))
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        let layoutURL = target.appendingPathComponent("Sources/Workbench.ui")
        var workbench = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: layoutURL)) as? [String: Any])
        var actions = try #require(workbench["actions"] as? [String: Any])
        actions["networkResult"] = "networkResult"
        workbench["actions"] = actions
        try JSONSerialization.data(withJSONObject: workbench).write(to: layoutURL)
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        return try EditorStudioPluginWorkbenchController(definition: definition)
    }
}

@Suite("Studio plugin network transport")
struct EditorStudioPluginNetworkTransportTests {
    @Test func matchesWildcardAndPathBoundaries() throws {
        let policy = try policy([
            ["url": "https://*.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]],
            ["url": "https://catalog.example.com/v1/listings", "methods": ["GET", "POST"], "operations": ["json"]]
        ])
        try policy.authorize(try #require(URL(string: "https://eu.cdn.example.com/assets/2026/model.glb?signature=secret")), method: .get, operation: .download)
        try policy.authorize(try #require(URL(string: "https://catalog.example.com/v1/listings?q=bench")), method: .post, operation: .json)
        for rawURL in [
            "https://cdn.example.com/assets/model.glb", "https://eu.cdn.example.com.evil.test/assets/model.glb",
            "https://west.eu.cdn.example.com/assets/model.glb", "https://eu.cdn.example.com/assets",
            "https://catalog.example.com/v1/listings/child"
        ] {
            let url = try #require(URL(string: rawURL))
            #expect(throws: EditorStudioNetworkPolicy.Failure.self) {
                try policy.authorize(url, method: .get, operation: .download)
            }
        }
    }

    @Test func broadenedRulesRequireNewConsent() throws {
        let granted = try policy([
            ["url": "https://catalog.example.com/v1/listings", "methods": ["GET"], "operations": ["json"]],
            ["url": "https://eu.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]]
        ])
        let reordered = try policy([
            ["url": "https://eu.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]],
            ["url": "https://catalog.example.com/v1/listings", "methods": ["GET"], "operations": ["json"]]
        ])
        let widened = try policy([
            ["url": "https://catalog.example.com/v1/**", "methods": ["GET"], "operations": ["json"]],
            ["url": "https://eu.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]]
        ])
        let expandedMethod = try policy([
            ["url": "https://catalog.example.com/v1/listings", "methods": ["GET", "POST"], "operations": ["json"]],
            ["url": "https://eu.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]]
        ])
        #expect(granted.covers(reordered))
        #expect(!granted.covers(widened))
        #expect(!granted.covers(expandedMethod))
    }

    @Test func redirectsReauthorizeAndStripCrossOriginCredentials() throws {
        let policy = try policy([
            ["url": "https://catalog.example.com/v1/**", "methods": ["GET"], "operations": ["json"]],
            ["url": "https://cdn.example.com/assets/**", "methods": ["GET"], "operations": ["json"]]
        ])
        let original = try #require(URL(string: "https://catalog.example.com/v1/listings"))
        let response = try #require(HTTPURLResponse(
            url: original,
            statusCode: 302,
            httpVersion: nil,
            headerFields: ["Location": "https://cdn.example.com/assets/model.json"]
        ))
        var redirected = URLRequest(url: try #require(URL(string: "https://cdn.example.com/assets/model.json")))
        redirected.httpMethod = "GET"
        redirected.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        redirected.setValue("session=secret", forHTTPHeaderField: "Cookie")
        let approved = try EditorStudioNetworkService.approvedRedirect(response, request: redirected, policy: policy, operation: .json)
        #expect(approved.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(approved.value(forHTTPHeaderField: "Cookie") == nil)
        let denied = URLRequest(url: try #require(URL(string: "https://unapproved.example/model.json")))
        #expect(throws: EditorStudioNetworkPolicy.Failure.self) {
            _ = try EditorStudioNetworkService.approvedRedirect(response, request: denied, policy: policy, operation: .json)
        }
    }

    @Test func interruptedDownloadResumesWithValidatorAndReturnsOpaqueReference() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioNetworkResume-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        StudioResumeFixtureProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StudioResumeFixtureProtocol.self]
        let access = EditorStudioPluginAccess()
        let service = EditorStudioNetworkService(
            storage: try EditorStudioPluginStorage(project: root, plugin: "studio.network-fixture"),
            access: access,
            policy: try policy([
                ["url": "https://fixture.invalid/assets/**", "methods": ["GET"], "operations": ["download"]]
            ]),
            configuration: configuration
        )
        let download = EditorStudioNetworkService.Download(
            url: try #require(URL(string: "https://fixture.invalid/assets/model.glb?signature=first")),
            id: "model",
            length: 8
        )
        await #expect(throws: EditorStudioNetworkService.Failure.self) {
            _ = try await service.download(download) { bytes, _ in
                if bytes == 4 { StudioResumeFixtureProtocol.disconnectAfterBody() }
            }
        }
        let resumed = EditorStudioNetworkService.Download(
            url: try #require(URL(string: "https://fixture.invalid/assets/model.glb?signature=refreshed")),
            id: download.id,
            length: download.length
        )
        let progress = Mutex<[(Int64, Int64?)]>([])
        let reference = try await service.download(resumed) { bytes, total in
            progress.withLock { $0.append((bytes, total)) }
        }
        #expect(reference.uuidString.count == 36)
        #expect(StudioResumeFixtureProtocol.ranges() == [nil, "bytes=4-"])
        #expect(StudioResumeFixtureProtocol.validators() == [nil, "\"model-v1\""])
        #expect(progress.withLock { $0.last?.0 } == 8)
        #expect(progress.withLock { $0.last?.1 } == 8)
        let file = try await service.file(reference)
        #expect(file.lastPathComponent == "complete")
        #expect(try Data(contentsOf: file) == Data([0, 1, 2, 3, 4, 5, 6, 7]))
        access.retire()
        await #expect(throws: EditorStudioPluginManifest.Failure.self) { _ = try await service.file(reference) }
        await #expect(throws: EditorStudioPluginManifest.Failure.self) { _ = try await service.download(resumed) }
    }

    @Test func archiveReadsVerifiedModelsAndRejectsTraversal() throws {
        let archive = try EditorStudioPluginArchive(try Self.hex(Self.modelsZIP))
        #expect(archive.models.map(\.path) == ["pack/a.glb", "pack/b.glb"])
        #expect(try archive.read(archive.models[0], limit: 64) == Data("glTF-stored".utf8))
        #expect(try archive.read(archive.models[1], limit: 1_024) == Data(String(repeating: "glTF-deflated ", count: 20).utf8))
        #expect(throws: (any Error).self) { _ = try archive.read(archive.models[1], limit: 16) }
        var corrupted = try Self.hex(Self.modelsZIP)
        corrupted[41] ^= 0xFF
        let damaged = try EditorStudioPluginArchive(corrupted)
        #expect(throws: (any Error).self) { _ = try damaged.read(damaged.models[0], limit: 64) }
        #expect(throws: (any Error).self) { _ = try EditorStudioPluginArchive(try Self.hex(Self.traversalZIP)) }
    }

    @Test func archivePacksGLTFWithBuffersAndTexturesIntoSelfContainedGLB() throws {
        var positions = Data()
        for value: Float in [0, 0, 0, 1, 0, 0, 0, 1, 0] { withUnsafeBytes(of: value.bitPattern.littleEndian) { positions.append(contentsOf: $0) } }
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        func document(image: String) -> Data {
            Data("""
            {"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0},"material":0}]}],
             "materials":[{"pbrMetallicRoughness":{"baseColorTexture":{"index":0}}}],
             "textures":[{"source":0}],"images":[{"uri":"\(image)"}],
             "buffers":[{"uri":"./tri.bin","byteLength":36}],"bufferViews":[{"buffer":0,"byteLength":36,"target":34962}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,1,0]}]}
            """.utf8)
        }
        let archive = try EditorStudioPluginArchive(Self.storedZIP([
            ("bench/scene.gltf", document(image: "textures/base%20color.png")), ("bench/tri.bin", positions),
            ("bench/textures/base color.png", png)
        ]))
        #expect(archive.models.map(\.path) == ["bench/scene.gltf"])
        let glb = try archive.model(archive.models[0], limit: 1_048_576)
        #expect(glb.prefix(4) == Data("glTF".utf8))
        try EditorModelAssetImporter.requireSelfContainedGLB(glb)
        _ = try NativeGLTFLoader().load(data: glb, allowExternalResources: false)
        let escaping = try EditorStudioPluginArchive(Self.storedZIP([
            ("bench/scene.gltf", document(image: "../secret.png")), ("bench/tri.bin", positions), ("secret.png", png)
        ]))
        #expect(throws: (any Error).self) { _ = try escaping.model(escaping.models[0], limit: 1_048_576) }
        #expect(throws: (any Error).self) { _ = try archive.model(archive.models[0], limit: 64) }
    }

    private static func storedZIP(_ files: [(String, Data)]) -> Data {
        var data = Data()
        var directory = Data()
        func u16(_ value: Int, _ target: inout Data) { withUnsafeBytes(of: UInt16(value).littleEndian) { target.append(contentsOf: $0) } }
        func u32(_ value: UInt32, _ target: inout Data) { withUnsafeBytes(of: value.littleEndian) { target.append(contentsOf: $0) } }
        for (name, bytes) in files {
            let offset = data.count
            let crc = EditorStudioPluginArchive.crc32(bytes)
            let path = Data(name.utf8)
            u32(0x0403_4B50, &data); u16(20, &data); u16(0, &data); u16(0, &data); u16(0, &data); u16(0, &data)
            u32(crc, &data); u32(UInt32(bytes.count), &data); u32(UInt32(bytes.count), &data); u16(path.count, &data); u16(0, &data)
            data.append(path); data.append(bytes)
            u32(0x0201_4B50, &directory); u16(20, &directory); u16(20, &directory); u16(0, &directory); u16(0, &directory)
            u16(0, &directory); u16(0, &directory); u32(crc, &directory); u32(UInt32(bytes.count), &directory)
            u32(UInt32(bytes.count), &directory); u16(path.count, &directory); u16(0, &directory); u16(0, &directory)
            u16(0, &directory); u16(0, &directory); u32(0, &directory); u32(UInt32(offset), &directory); directory.append(path)
        }
        let start = data.count
        data.append(directory)
        u32(0x0605_4B50, &data); u16(0, &data); u16(0, &data); u16(files.count, &data); u16(files.count, &data)
        u32(UInt32(directory.count), &data); u32(UInt32(start), &data); u16(0, &data)
        return data
    }

    @Test @MainActor
    func consentRevisionTracksCodeButNotNetworkRules() throws {
        func definition(source: String, rules: String) throws -> EditorStudioToolDefinition {
            let manifest = Data(#"{"version":2,"id":"studio.fixture","network":{"rules":\#(rules),"authentication":{"id":"a"}}}"#.utf8)
            let schema = try #require(try AdaScriptSchemaParser.parseTools(sources: [.init(path: "Tool.ada", source: Self.toolSource)]).first)
            return EditorStudioToolDefinition(
                schema: schema,
                sources: [.init(path: "Tool.ada", source: source)],
                directory: URL(fileURLWithPath: "/fixture"),
                manifest: nil,
                manifestRevision: manifest.base64EncodedString() + "|" + Data("layout".utf8).base64EncodedString()
            )
        }
        let base = EditorStudioToolHost.revisionWithoutNetworkRules(try definition(source: "a", rules: "[1]"))
        #expect(base == EditorStudioToolHost.revisionWithoutNetworkRules(try definition(source: "a", rules: "[1, 2]")))
        #expect(base != EditorStudioToolHost.revisionWithoutNetworkRules(try definition(source: "b", rules: "[1]")))
    }

    private static let toolSource = """
    @tool(id: "studio.fixture", name: "Fixture", version: "1.0.0", api: 4, platforms: ["windows"], permissions: ["editor.plugins.library", "network"])
    class Fixture { func activate(editor) {} }
    """

    @Test func authenticationRequiresAuthorizedTokenEndpointAndRenewedConsent() throws {
        let provider: [String: Any] = [
            "id": "fixture", "title": "Fixture", "signIn": "https://login.example.com/start?client=1",
            "token": "https://auth.example.com/oauth/token", "clientID": "client", "origins": ["https://catalog.example.com"]
        ]
        let rules: [[String: Any]] = [
            ["url": "https://auth.example.com/oauth/token", "methods": ["POST"], "operations": ["json"]],
            ["url": "https://catalog.example.com/v1/**", "methods": ["GET"], "operations": ["json"]]
        ]
        let granted = try JSONDecoder().decode(
            EditorStudioNetworkPolicy.self, from: JSONSerialization.data(withJSONObject: ["rules": rules, "authentication": provider])
        )
        #expect(try policy(rules).covers(policy(rules)))
        #expect(!(try policy(rules)).covers(granted))
        #expect(granted.covers(try JSONDecoder().decode(EditorStudioNetworkPolicy.self, from: JSONEncoder().encode(granted))))
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(
                EditorStudioNetworkPolicy.self, from: JSONSerialization.data(withJSONObject: ["rules": [rules[1]], "authentication": provider])
            )
        }
    }

    private static let modelsZIP = """
    504b0304140000000000000021004d0d14500b0000000b0000000a0000007061636b2f612e676c62676c54462d73746f726564504b03041400000008000000\
    210059427f4514000000180100000a0000007061636b2f622e676c624bcf0971d34d494dcb492c494d51481fe5417900504b0304140000000000000021008316\
    dc8c0100000001000000150000005f5f4d41434f53582f7061636b2f2e5f612e676c6278504b01021400140000000000000021004d0d14500b0000000b000000\
    0a00000000000000000000008001000000007061636b2f612e676c62504b010214001400000008000000210059427f4514000000180100000a00000000000000\
    000000008001330000007061636b2f622e676c62504b01021400140000000000000021008316dc8c01000000010000001500000000000000000000008001\
    6f0000005f5f4d41434f53582f7061636b2f2e5f612e676c62504b05060000000003000300b3000000a30000000000
    """
    private static let traversalZIP = """
    504b0304140000000000000021008316dc8c01000000010000000b0000002e2e2f6576696c2e676c6278504b01021400140000000000000021008316dc8c\
    01000000010000000b00000000000000000000008001000000002e2e2f6576696c2e676c62504b05060000000001000100390000002a0000000000
    """

    private static func hex(_ text: String) throws -> Data {
        var data = Data()
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            data.append(try #require(UInt8(text[index..<next], radix: 16)))
            index = next
        }
        return data
    }

    private func policy(_ rules: [[String: Any]]) throws -> EditorStudioNetworkPolicy {
        try JSONDecoder().decode(EditorStudioNetworkPolicy.self, from: JSONSerialization.data(withJSONObject: ["rules": rules]))
    }
}

private final class StudioResumeFixtureProtocol: URLProtocol {
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var requests = 0
        private var ranges: [String?] = []
        private var validators: [String?] = []
        private var disconnect: (() -> Void)?

        func armDisconnect(_ action: @escaping () -> Void) {
            lock.lock()
            disconnect = action
            lock.unlock()
        }

        func disconnectAfterBody() {
            lock.lock()
            let action = disconnect
            disconnect = nil
            lock.unlock()
            action?()
        }

        func next(range: String?, validator: String?) -> Int {
            lock.lock()
            defer { lock.unlock() }
            requests += 1
            ranges.append(range)
            validators.append(validator)
            return requests
        }

        func reset() {
            lock.lock()
            defer { lock.unlock() }
            requests = 0
            ranges = []
            validators = []
            disconnect = nil
        }

        func snapshot() -> ([String?], [String?]) {
            lock.lock()
            defer { lock.unlock() }
            return (ranges, validators)
        }
    }

    private static let state = State()

    static func reset() { state.reset() }
    static func disconnectAfterBody() { state.disconnectAfterBody() }
    static func ranges() -> [String?] { state.snapshot().0 }
    static func validators() -> [String?] { state.snapshot().1 }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let invocation = Self.state.next(
            range: request.value(forHTTPHeaderField: "Range"),
            validator: request.value(forHTTPHeaderField: "If-Range")
        )
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: invocation == 1 ? 200 : 206,
                  httpVersion: "HTTP/1.1",
                  headerFields: invocation == 1 ? [
                      "Content-Type": "application/octet-stream", "Content-Length": "8", "Content-Encoding": "identity", "ETag": "\"model-v1\""
                  ] : [
                      "Content-Type": "application/octet-stream", "Content-Length": "4", "Content-Encoding": "identity", "Content-Range": "bytes 4-7/8", "ETag": "\"model-v1\""
                  ]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        // URLSession may discard buffered data when failure arrives before its data delegate.
        if invocation == 1 {
            Self.state.armDisconnect { [weak self] in
                guard let self else {
                    return
                }
                self.client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            }
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: invocation == 1 ? Data([0, 1, 2, 3]) : Data([4, 5, 6, 7]))
        if invocation != 1 {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
