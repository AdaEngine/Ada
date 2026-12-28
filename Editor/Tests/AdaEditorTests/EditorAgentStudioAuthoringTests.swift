import AdaEngine
@testable import AdaEditor
import Foundation
import MCP
import Testing

#if os(macOS) || os(Windows) || os(Linux)
@MainActor
@Suite struct EditorAgentStudioAuthoringTests {
    @Test func nativeCatalogAdvertisesAllThreeTools() {
        let names = Set(EditorAgentAuthoringMCPTools.tools().map(\.name))
        #expect(names.isSuperset(of: ["editor.audio.mixer.get", "editor.audio.mixer.apply", "editor.shader.get", "editor.shader.apply",
                                     "editor.terrain.get", "editor.terrain.apply"]))
    }

    @Test func audioChangesShareTheProjectAssetAndRespectItsRevision() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioAudioAuthoring-" + UUID().uuidString)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = EditorProjectReference(name: "Audio authoring", path: root.path)
        let editor = EditorViewModel(project: project)
        let initial = try await EditorAgentStudioAuthoring.execute("editor.audio.mixer.get", arguments: [:], in: editor)
        #expect(initial["revision"] as? String == "missing")
        let configuration = AudioMixerConfiguration.standard
        let text = String(decoding: try JSONEncoder().encode(configuration), as: UTF8.self)
        let committed = try await EditorAgentStudioAuthoring.execute("editor.audio.mixer.apply", arguments: [
            "action": "configure", "expectedRevision": "missing", "configurationJSON": .string(text)
        ], in: editor)
        let file = assets.appendingPathComponent(AudioMixerConfiguration.relativeAssetPath)
        #expect(try JSONDecoder().decode(AudioMixerConfiguration.self, from: Data(contentsOf: file)) == configuration)
        #expect(committed["revision"] as? String == editor.audioMixer.revision)
        await #expect(throws: (any Error).self) {
            _ = try await EditorAgentStudioAuthoring.execute("editor.audio.mixer.apply", arguments: [
                "action": "removeBus", "expectedRevision": "missing", "busID": "sfx", "replacementID": "ui"
            ], in: editor)
        }
        #expect(editor.audioMixer.configuration == configuration)
        #expect(editor.audioMixer.history(redo: false, in: editor))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func denyPermissionBlocksWritesAndKeepsReadsAvailable() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioAuthoringDenied-" + UUID().uuidString)
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = EditorProjectReference(name: "Denied authoring", path: root.path)
        let settings = EditorAgentSettingsStore(fileURL: nil)
        let agent = EditorAgentViewModel(project: project, settings: settings)
        let editor = EditorViewModel(project: project, agent: agent)
        settings.agentPermissionMode = .deny
        let configuration = String(decoding: try JSONEncoder().encode(AudioMixerConfiguration.standard), as: UTF8.self)
        let arguments: [String: Value] = ["action": "configure", "expectedRevision": "missing", "configurationJSON": .string(configuration)]
        for kind in ["audio.mixer", "shader", "terrain"] {
            do {
                _ = try await EditorAgentStudioAuthoring.execute("editor.\(kind).apply", arguments: arguments, in: editor)
                Issue.record("An authoring tool executed in Deny mode: \(kind)")
            } catch {
                #expect(error.localizedDescription == "Studio's agent permission settings deny project changes.")
            }
        }
        let after = try await EditorAgentStudioAuthoring.execute("editor.audio.mixer.get", arguments: [:], in: editor)
        #expect(after["revision"] as? String == "missing")
        #expect(!FileManager.default.fileExists(atPath: assets.appendingPathComponent(AudioMixerConfiguration.relativeAssetPath).path))
    }
}
#endif
