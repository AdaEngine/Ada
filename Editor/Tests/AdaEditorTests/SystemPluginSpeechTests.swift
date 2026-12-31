#if os(Windows) || os(Linux)
import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Script-owned speech providers", .serialized)
@MainActor
struct SystemPluginSpeechTests {
    private typealias Store = EditorStudioExtensionStore
    private typealias Model = EditorStudioExtensionViewModel

    private func provider(
        id: String,
        name: String,
        register: Bool,
        signing: SystemPluginSigning,
        root: URL,
        store: Store
    ) async throws -> Store.InventoryItem {
        let host = try #require(EditorStudioExtensionPlatform.current)
        let program = host == .windowsX64 ? "worker.exe" : "worker"
        let source = """
            @tool(id: "\(id)", name: "\(name)", api: 5, version: "1.0.0",
                  platforms: ["windows", "linux"], permissions: ["speech", "process"])
            class Voice {
                func activate(editor) { \(register ? "editor.speech.register([\"fr\"], \"f32le-16000-mono\");" : "") }
                func onSpeechEvent(editor, request) {
                    if (request["status"] == "start") { editor.speech.ready(); }
                    if (request["status"] == "audio") { editor.speech.preview("Bonjour"); editor.speech.ready(); }
                    if (request["status"] == "finish") { editor.speech.finish("\(name)"); }
                }
                func onSystemEvent(editor, reply) {}
            }
            """
        let system: [String: Any] = [
            "kind": "speech", "entry": "Speech.ada",
            "speech": ["name": name, "languages": ["fr"], "format": "f32le-16000-mono"] as [String: Any],
            "programs": [["id": "service", "file": program, "arguments": [["fr"]]] as [String: Any]]
        ]
        let files = try signing.package(
            platform: host,
            id: id,
            entry: "Speech.ada",
            worker: program,
            system: system,
            payload: ["Speech.ada": Data(source.utf8), program: StudioExtensionTestExecutable.header(for: host)],
            capability: "speech.transcribe"
        )
        let archive = try signing.archive(files, in: root)
        let candidate = try await store.inspect(archive)
        return try await store.install(candidate)
    }

    @Test func explicitSelectionAndInertScript() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("Project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let signing = SystemPluginSigning()
        let store = Store(root: root.appendingPathComponent("Store"), studioVersion: "1.0.0", speechPublishers: [signing.publisher])
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let model = Model(store: store, defaults: defaults)
        let first = try await provider(id: "org.test.alpha", name: "Alpha", register: true, signing: signing, root: root, store: store)
        let second = try await provider(id: "org.test.bravo", name: "Bravo", register: true, signing: signing, root: root, store: store)
        await model.reload()
        #expect(model.speechRelease(in: project) == nil)
        model.enable(first, project: project)
        model.enable(second, project: project)
        #expect(model.speechRelease(in: project) == second)
        #expect(model.speechRelease(in: root) == nil)
        let opened = try? await EditorSystemSpeech.open(second, model: model, project: project, language: "fr") { true }
        let session = try #require(opened, "Expected a registered provider")
        try await session.append(.init(format: .init(), frameCount: 48, data: Data(repeating: 0, count: 192)))
        #expect(try await session.finish() == "Bravo")
        var iterator = session.previews.makeAsyncIterator()
        #expect(await iterator.next() == "Bonjour")
        let abandoned = try await EditorSystemSpeech.open(second, model: model, project: project, language: "fr") { true }
        model.revoke(second, project: project)
        #expect(model.speechRelease(in: project) == nil)
        await #expect(throws: (any Error).self) { try await abandoned.finish() }
        let inert = try await provider(id: "org.test.none", name: "None", register: false, signing: signing, root: root, store: store)
        await model.reload()
        model.enable(inert, project: project)
        await #expect(throws: (any Error).self) {
            try await EditorSystemSpeech.open(inert, model: model, project: project, language: "fr") { true }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_SYSTEM_SPEECH_FIXTURE"] != nil))
    func signedWorkerAndScriptUpdate() async throws {
        let env = ProcessInfo.processInfo.environment
        let packages = URL(fileURLWithPath: try #require(env["ADA_SYSTEM_SPEECH_FIXTURE"]))
        let input = URL(fileURLWithPath: try #require(env["ADA_VOICE_FIXTURE"]))
        let samples = try Data(contentsOf: input)
        let publisher = try Data(contentsOf: packages.appendingPathComponent("publisher.pub"))
        let host = try #require(EditorStudioExtensionPlatform.current)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent("Project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let store = Store(root: root.appendingPathComponent("Store"), studioVersion: "1.0.0", speechPublishers: [publisher])
        let untrusted = Store(root: root.appendingPathComponent("Other"), studioVersion: "1.0.0")
        let model = Model(store: store, defaults: defaults)
        for suffix in ["", "-update"] {
            let url = packages.appendingPathComponent(host.rawValue + suffix + ".zip")
            await #expect(throws: (any Error).self) { try await untrusted.inspect(url) }
            let candidate = try await store.inspect(url)
            let item = try await store.install(candidate)
            await model.reload()
            #expect(model.speechRelease(in: project) == nil)
            model.enable(item, project: project)
            let session = try await EditorSystemSpeech.open(item, model: model, project: project, language: "en") { true }
            for start in stride(from: 0, to: samples.count, by: 19_200) {
                let pcm = samples.subdata(in: start..<min(samples.count, start + 19_200))
                try await session.append(.init(format: .init(), frameCount: pcm.count / 4, data: pcm))
            }
            let final = try await session.finish()
            var iterator = session.previews.makeAsyncIterator()
            #expect(await iterator.next()?.isEmpty == false)
            #expect(final.lowercased().contains("bridge"))
            #expect(final.hasPrefix("Updated ") == !suffix.isEmpty)
            let cancelled = try await EditorSystemSpeech.open(item, model: model, project: project, language: "ru") { true }
            await cancelled.cancel()
            await #expect(throws: SpeechRecognitionError.closed) { try await cancelled.finish() }
        }
    }
}
#endif
