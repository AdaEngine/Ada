@_spi(AdaEngine) import AdaEngine
import Foundation
import MCP
import Testing

@testable import AdaEditor

@Suite("Tweak agent tools", .serialized)
@MainActor
struct EditorAgentTweakToolsTests {
    private static let light = EditorBuiltInComponentType.pointLight3D
    private static let scenePath = "Assets/Scenes/Cave.ascn"

    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "TweakTools")))
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    /// Ada AI is offered only the tools of its server contract, so it uses the file tools. Tweak tools belong to Studio's MCP server.
    @Test func tweakToolsAreMCPToolsThatDeclareWhatChanges() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let annotations = Dictionary(uniqueKeysWithValues: EditorAgentTweakTools.tools().map { ($0.name, $0.annotations?.readOnlyHint ?? false) })
        #expect(annotations == ["editor.tweaks.list": true, "editor.tweaks.save": false, "editor.tweaks.remove": false])
        let mobile = EditorMobileAgentToolService(projectURL: fixture.root)
        for host in [EditorCloudToolHost(projectURL: fixture.root), EditorCloudToolHost(projectURL: fixture.root, mobile: mobile)] {
            #expect(try !host.tools().contains { $0.name.hasPrefix("editor_tweaks_") })
        }
    }

    @Test func savingStoresAGroupAndMarksTheTabWithoutTouchingTheScene() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let content = fixture.editor.workbench.activeSceneDocument?.content
        let saved = try fixture.call("editor.tweaks.save", Self.request())
        #expect((saved["controls"] as? [[String: Any]])?.first?["matches"] as? Int == 2)
        let group = try EditorTweakGroup.parse(String(contentsOf: fixture.fileURL, encoding: .utf8))
        #expect(group.controls.first?.component == Self.light)
        #expect(fixture.editor.tweaks.hasUnseenGroups)
        #expect(fixture.editor.workbench.activeSceneDocument?.content == content)

        let listed = try fixture.call("editor.tweaks.list", .object([:]))
        let entry = try #require((listed["groups"] as? [[String: Any]])?.first)
        #expect(entry["name"] as? String == "torches")
        #expect(entry["title"] as? String == "Torches")
        let control = try #require((entry["controls"] as? [[String: Any]])?.first)
        #expect(control["state"] as? String == "ready")
        #expect(control["value"] as? String == "2")
        #expect(control["matches"] as? Int == 2)

        _ = try fixture.call("editor.tweaks.remove", ["name": "torches"])
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    @Test func listedControlsCanBeSavedAgainUnchanged() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.call("editor.tweaks.save", Self.request())
        let stored = try String(contentsOf: fixture.fileURL, encoding: .utf8)
        let listed = try fixture.call("editor.tweaks.list", .object([:]))
        let entry = try #require((listed["groups"] as? [[String: Any]])?.first)
        let controls = try #require(entry["controls"] as? [[String: Any]])
        #expect((controls.first?["targets"] as? [String: Any])?["name"] as? String == "Torch*")
        #expect(controls.first?["max"] as? Double == 32)
        // Exactly as listed, with the state keys that describe the scene.
        let request: [String: Any] = [
            "name": "torches",
            "title": entry["title"] ?? "",
            "scene": entry["scene"] ?? "",
            "controls": controls,
        ]
        let data = try JSONSerialization.data(withJSONObject: request)
        _ = try fixture.call("editor.tweaks.save", try JSONDecoder().decode(EditorCloudValue.self, from: data))
        #expect(try String(contentsOf: fixture.fileURL, encoding: .utf8) == stored)
    }

    @Test func aGroupWithOneBadControlIsRejectedWhole() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for (field, pattern) in [("missing", "Torch*"), ("intensity", "Nothing*")] {
            let message = try fixture.failure("editor.tweaks.save", Self.request(field: field, pattern: pattern))
            #expect(message.contains("brightness"))
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    @Test func deniedPermissionBlocksChangesButNotReading() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.call("editor.tweaks.save", Self.request())
        fixture.editor.agent.agentPermissionMode = .deny
        _ = try fixture.failure("editor.tweaks.save", Self.request())
        _ = try fixture.failure("editor.tweaks.remove", ["name": "torches"])
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))
        let listed = try fixture.call("editor.tweaks.list", .object([:]))
        #expect((listed["groups"] as? [[String: Any]])?.count == 1)
    }

    @Test func fileToolsWriteOnlyValidTweakFiles() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        EditorAgentMCPTools.shared.activate(fixture.editor)
        let tools = try EditorCloudToolHost(projectURL: fixture.root).tools()
        let write = try #require(tools.first { $0.name == "editor_file_write" })
        let patch = try #require(tools.first { $0.name == "editor_file_patch" })
        let list = try #require(tools.first { $0.name == "editor_files_list" })
        await #expect(throws: (any Error).self) {
            _ = try await write.invoke(["path": "Tweaks/torches.tweak", "content": .string(Self.yaml(field: "missing"))])
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
        _ = try? await write.invoke(["path": "Tweaks/torches.tweak", "content": .string(Self.yaml(field: "intensity"))])
        #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))
        #expect(fixture.editor.tweaks.hasUnseenGroups)
        let files = (try? await list.invoke(.object([:]))) ?? ""
        #expect(files.contains("Tweaks/torches.tweak"))
        await #expect(throws: (any Error).self) {
            _ = try await patch.invoke(["path": "Tweaks/torches.tweak", "oldText": "field: intensity", "newText": "field: missing"])
        }
        #expect((try? String(contentsOf: fixture.fileURL, encoding: .utf8)) == Self.yaml(field: "intensity"))
        for path in ["Tweaks/notes.md", "Assets/torches.tweak"] {
            await #expect(throws: (any Error).self) {
                _ = try await write.invoke(["path": .string(path), "content": "text"])
            }
        }
    }

    @Test func emptyingATweakFileWithTheFileToolsRemovesTheGroup() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        EditorAgentMCPTools.shared.activate(fixture.editor)
        let tools = try EditorCloudToolHost(projectURL: fixture.root).tools()
        let write = try #require(tools.first { $0.name == "editor_file_write" })
        let patch = try #require(tools.first { $0.name == "editor_file_patch" })
        await #expect(throws: (any Error).self) {
            _ = try await write.invoke(["path": "Tweaks/empty.tweak", "content": "version: 1\ntitle: Empty\ncontrols: []\n"])
        }
        let yaml = Self.yaml(field: "intensity")
        _ = try await write.invoke(["path": "Tweaks/torches.tweak", "content": .string(yaml)])
        #expect(fixture.editor.tweaks.files.map(\.name) == ["torches"])
        let controls = try #require(yaml.range(of: "controls:"))
        let result = try? await patch.invoke(["path": "Tweaks/torches.tweak", "oldText": .string(String(yaml[controls.lowerBound...])), "newText": "controls: []\n"])
        #expect(result?.contains("Removed") == true)
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
        #expect(fixture.editor.tweaks.files.isEmpty)
    }

    @Test func tweakFilesChangedOutsideStudioAreNoticed() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(fixture.editor.tweaks.files.isEmpty)
        // Linux follows the folder itself, so it has to exist when watching starts.
        try FileManager.default.createDirectory(at: fixture.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fixture.editor.startProjectFileWatching()
        try await Task.sleep(for: .milliseconds(300))
        try Self.yaml(field: "intensity").write(to: fixture.fileURL, atomically: true, encoding: .utf8)
        for _ in 0..<100 where fixture.editor.tweaks.files.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(fixture.editor.tweaks.files.map(\.name) == ["torches"])
        try FileManager.default.removeItem(at: fixture.fileURL)
        for _ in 0..<100 where !fixture.editor.tweaks.files.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(fixture.editor.tweaks.files.isEmpty)
    }

    @Test func watchingOneFolderReportsPathsFromTheProjectRoot() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let folder = fixture.fileURL.deletingLastPathComponent()
        let root = folder.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var seen: Set<String> = []
        let watcher = EditorProjectFileWatcher(root: root, folder: "Tweaks") { seen.formUnion($0) }
        try watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(300))
        try "outside".write(to: root.appendingPathComponent("outside.txt"), atomically: true, encoding: .utf8)
        try Self.yaml(field: "intensity").write(to: fixture.fileURL, atomically: true, encoding: .utf8)
        for _ in 0..<100 where !seen.contains("Tweaks/torches.tweak") {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(seen.contains("Tweaks/torches.tweak"))
        #expect(!seen.contains("outside.txt"))
    }

    @Test func theBundledSkillTeachesBothWaysToCreateATweak() throws {
        let skill = try #require(EditorAgentSkillStore.bundledSkills().first { $0.id == "ada-tweaks" })
        #expect(skill.instructions.contains("editor.tweaks.save"))
        #expect(skill.instructions.contains("Tweaks/"))
    }

    private static func request(field: String = "intensity", pattern: String = "Torch*") -> EditorCloudValue {
        [
            "name": "torches",
            "title": "Torches",
            "scene": .string(scenePath),
            "controls": .array([
                [
                    "id": "brightness",
                    "label": "Brightness",
                    "kind": "number",
                    "min": 0,
                    "max": 32,
                    "targets": ["name": .string(pattern)],
                    "component": .string(String(light.split(separator: ".").last ?? "")),
                    "field": .string(field),
                ],
            ]),
        ]
    }

    private static func yaml(field: String) -> String {
        """
        version: 1
        title: Torches
        scene: \(scenePath)
        controls:
          - id: brightness
            label: Brightness
            kind: number
            min: 0
            max: 32
            targets:
              name: "Torch*"
            component: \(light)
            field: \(field)
        """
    }

    @MainActor
    private final class Fixture {
        let root: URL
        let editor: EditorViewModel

        var fileURL: URL { root.appendingPathComponent("Tweaks/torches.tweak") }

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("tweak-tools-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets/Scenes"), withIntermediateDirectories: true)
            try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Cave", buildSystem: .adaScript), at: root)
            let model = EditorSceneModel(
                scene: .init(id: "cave", name: "Cave"),
                entities: (1...2).map { index in
                    EditorSceneEntity(id: "torch\(index)", name: "Torch \(index)", enabled: true, components: [light: ["intensity": .double(2)]])
                }
            )
            let content = try model.encodedYAML()
            let url = root.appendingPathComponent(scenePath)
            try content.write(to: url, atomically: true, encoding: .utf8)
            editor = EditorViewModel(project: EditorProjectReference(name: "Cave", path: root.path))
            editor.workbench.open(
                .scene(
                    .init(
                        id: "scene:\(scenePath)",
                        title: "Cave.ascn",
                        relativePath: scenePath,
                        absolutePath: url.path,
                        content: content,
                        lastSavedContent: content,
                        sceneModel: model,
                        isDirty: false,
                        loadSummary: .init(entityCount: model.entities.count, warnings: [])
                    )
                )
            )
            editor.agent.agentPermissionMode = .allowOnce
        }

        func call(_ name: String, _ arguments: EditorCloudValue) throws -> [String: Any] {
            let result = try handle(name, arguments)
            #expect(result.isError != true, "\(text(of: result))")
            return try #require(JSONSerialization.jsonObject(with: Data(text(of: result).utf8)) as? [String: Any])
        }

        /// The error an agent would read. Records an issue when the call succeeds.
        func failure(_ name: String, _ arguments: EditorCloudValue) throws -> String {
            let result = try handle(name, arguments)
            #expect(result.isError == true, "\(name) should have failed")
            return text(of: result)
        }

        private func handle(_ name: String, _ arguments: EditorCloudValue) throws -> CallTool.Result {
            let values = try JSONDecoder().decode([String: Value].self, from: JSONEncoder().encode(arguments))
            return EditorAgentTweakTools.handle(name: name, arguments: values, viewModel: editor, allowsChanges: editor.agent.agentPermissionMode != .deny)
        }

        private func text(of result: CallTool.Result) -> String {
            guard case let .text(text, _, _)? = result.content.first else {
                return ""
            }
            return text
        }

        func remove() {
            EditorAgentMCPTools.shared.deactivate(editor)
            editor.stopProjectFileWatching()
            try? FileManager.default.removeItem(at: root)
        }
    }
}
