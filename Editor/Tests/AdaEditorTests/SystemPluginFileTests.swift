@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("System plugin file access", .serialized)
@MainActor
struct SystemPluginFileTests {
    @Test func actionsRequireConsentAndRevokeWithTheRevision() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Plugin tests")))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let tool = root.appendingPathComponent("Tools/sample.files")
        let folder = tool.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = root.appendingPathComponent("Output")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let suite = "SystemPluginFileTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let host = EditorStudioToolHost(defaults: defaults)
        defer {
            host.close()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let manifest = """
            {"version":3,"id":"sample.files","actions":[],"system":{"kind":"panel","entry":"Sources/Files.ada",
             "roots":[{"id":"notes","kind":"workspace","path":"Output","access":["read","write"]}]}}
            """
        let source = """
            @tool(id: "sample.files", api: 5, platforms: ["windows","linux","macos"], permissions: ["workspace.read","workspace.write"])
            class Files {
                @export var status = "idle";
                func activate(editor) { editor.addPanel(id: "files", title: "Files", location: "right", ui: "Panel.ui"); }
                func save(editor) { editor.files.write("notes", "sample.bin", editor.bytes.of([0, 1, 128, 255])); }
                func escapeRoot(editor) { editor.files.writeText("notes", "../bad", "denied"); }
                func onSystemEvent(editor, reply) { status = reply["status"]; }
            }
            """
        let panel = """
            format: ada.ui
            schemaVersion: 1
            inputs:
              - name: status
                type: string
                defaultValue: idle
            actions:
              - name: save
              - name: escapeRoot
            root:
              id: status
              type: Text
              arguments:
                text: {binding: status}
            """
        try manifest.write(to: tool.appendingPathComponent("plugin.json"), atomically: true, encoding: .utf8)
        let script = folder.appendingPathComponent("Files.ada")
        try source.write(to: script, atomically: true, encoding: .utf8)
        try panel.write(to: folder.appendingPathComponent("Panel.ui"), atomically: true, encoding: .utf8)
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Files", buildSystem: .adaScript), at: root)
        let editor = EditorViewModel(project: .init(name: "Files", path: root.path), autosaveDelay: .seconds(60))
        host.open(projectURL: root, editor: editor)
        let file = destination.appendingPathComponent("sample.bin")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        host.enable("sample.files")
        let consent = try #require(host.permissionRequest)
        #expect(host.panels.isEmpty)
        host.approve(consent.id)
        let mounted = try #require(host.panels.first)
        mounted.session.context.perform("save")
        try await waitForStatus("completed", panel: mounted)
        #expect(try Data(contentsOf: file) == Data([0, 1, 128, 255]))
        mounted.session.context.perform("escapeRoot")
        try await waitForStatus("failed", panel: mounted)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("bad").path))
        try (source + "\n// changed").write(to: script, atomically: true, encoding: .utf8)
        host.reload()
        #expect(mounted.isRetired)
        #expect(!host.enabledIDs.contains("sample.files"))
        #expect(host.panels.isEmpty)
        host.enable("sample.files")
        let update = try #require(host.permissionRequest)
        try source.write(to: script, atomically: true, encoding: .utf8)
        host.approve(update.id)
        #expect(host.panels.isEmpty)
    }

    private func waitForStatus(_ expected: String, panel: EditorStudioToolPanel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while panel.session.context.value("status")?.string != expected, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(panel.session.context.value("status")?.string == expected)
    }
}
