import Foundation
import Testing

@testable import AdaEditor

@Suite("Signed system tools")
struct SystemPluginSignedTests {
    typealias Manifest = EditorStudioExtensionManifest
    private let signing = SystemPluginSigning()

    private func service(
        kind: String = "service",
        entry: String = "Run.ada",
        activation: String = "var x = 1 / 0;",
        speech: Bool = false,
        extra: [String: Data] = [:]
    ) throws -> [String: Data] {
        let source = """
            @tool(id: "org.example.command", name: "Command", api: 5, version: "1.0.0",
                  platforms: ["windows"], permissions: [\(speech ? "\"speech\", " : "")"process"])
            class Command {
                func activate(editor) { \(activation) }
                func run(editor) { editor.process.run("worker", [], null); }
                func onSpeechEvent(editor, request) {}
                func onSystemEvent(editor, reply) {}
            }
            """
        var system: [String: Any] = [
            "kind": kind, "entry": entry, "programs": [["id": "worker", "file": "worker.exe", "arguments": [[]]] as [String: Any]]
        ]
        if speech { system["speech"] = ["languages": ["en"], "name": "Command", "format": "f32le-16000-mono"] as [String: Any] }
        let payload = ["Run.ada": Data(source.utf8), "worker.exe": StudioExtensionTestExecutable.header(for: .windowsX64)]
        return try signing.package(
            platform: .windowsX64,
            id: "org.example.command",
            entry: entry,
            worker: "worker.exe",
            system: system,
            payload: payload.merging(extra) { _, rhs in rhs },
            capability: speech ? "speech.transcribe" : "studio.system"
        )
    }

    @Test func inspectInstallAndReloadAreInert() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try signing.archive(service(), in: root)
        let store = EditorStudioExtensionStore(root: root.appendingPathComponent("Releases"), studioVersion: "1.0.0", hostPlatform: .windowsX64)
        let inspected = try? await store.inspect(archive)
        let candidate = try #require(inspected, "Expected protocol 5 AdaScript service")
        #expect(candidate.verified.schema.apiVersion == 5)
        #expect(candidate.verified.sources.map(\.path) == ["Run.ada"])
        let item = try await store.install(candidate)
        #expect(await store.inventory() == [item])
        let package = try await store.toolPackage(for: item)
        #expect(package.verified.schema == candidate.verified.schema)
        try Data([1]).write(to: package.root.appendingPathComponent("Run.ada"))
        #expect(await store.inventory().isEmpty)
        await #expect(throws: (any Error).self) { try await store.toolPackage(for: item) }
    }

    @Test func rejectsInvalidContentAndUnreviewedSpeech() throws {
        var changed = try service()
        changed["Run.ada"] = Data([1])
        for package in try [
            changed, service(kind: "speech", speech: true), service(entry: "Missing.ada"), service(entry: "worker.exe"),
            service(activation: "var file;"), service(extra: ["hidden.exe": StudioExtensionTestExecutable.header(for: .windowsX64)])
        ] {
            #expect(throws: (any Error).self) {
                try Manifest.inspect(package, studioVersion: "1.0.0", host: .windowsX64)
            }
        }
        let plain = try service()
        #expect(throws: (any Error).self) {
            try Manifest.verify(plain, keys: [], studioVersion: "1.0.0", host: .windowsX64)
        }
    }
}
