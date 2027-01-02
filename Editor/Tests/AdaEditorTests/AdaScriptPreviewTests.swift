@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("AdaScript preview availability")
struct AdaScriptPreviewTests {
    @Test
    func previewSelectsUnsavedAndSiblingSourcesForTheActiveTarget() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Preview-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in ["Sources", ".ada"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try """
        {"activeBuildTargetID":"demo","buildTargets":[{"id":"demo","run":{"destination":"ipados"},
          "build":{"configuration":"release","adaScriptDefines":["DEMO"],"excludedFiles":["Sources/Skip.ada"]}}]}
        """.write(to: root.appendingPathComponent(".ada/project.json"), atomically: true, encoding: .utf8)
        let content = """
        #if DEMO && RELEASE && os(iOS)
        struct HUD: View { var body: some View { Panel() } }
        #else
        struct Other: View { var body: some View { Text("Debug") } }
        #endif
        """
        let sibling = """
        #if DEMO
        struct Panel: View { var body: some View { Text("Active") } }
        #else
        struct Other: View { var body: some View { Text("Debug") } }
        #endif
        """
        for (name, code) in [("HUD", "saved"), ("Panel", sibling), ("Skip", "#if os(Unknown)")] {
            try code.write(to: root.appendingPathComponent("Sources/\(name).ada"), atomically: true, encoding: .utf8)
        }
        let document = EditorTextDocument(id: "hud", title: "HUD.ada", relativePath: "Sources/HUD.ada", language: .ada, content: content)
        let declaration = EditorPreviewDeclaration(id: "HUD", title: "HUD", typeName: "HUD", line: 2, kind: .adaScript)
        let request = EditorAdaScriptPreviewBuildRequest(projectURL: root, document: document, packageModel: nil, declaration: declaration)
        let artifact = try await EditorAdaScriptPreviewBuilder().build(request)
        #expect(artifact.sources.count == 2)
        #expect(!artifact.sources.contains { $0.source.contains("#if") || $0.source.contains("Debug") })
        #expect(artifact.sources.contains { $0.source.contains("Active") })
        _ = try artifact.snapshot.makeView(project: root, sources: artifact.sources)
        #expect(try String(contentsOf: root.appendingPathComponent("Sources/HUD.ada"), encoding: .utf8) == "saved")
    }

    @Test
    func canvasRestoresPresentationWithoutKeepingAnInactiveSession() {
        let canvas = EditorPreviewCanvas()
        canvas.select("a")
        canvas.settings.choose("Phone")
        canvas.settings.rotate()
        canvas.settings.adjust(2)
        canvas.settings.split.resize(translation: -1000, availableWidth: 1400)
        canvas.settings.split.endDrag()
        #expect(canvas.settings.split.visibleWidth(1400) > 1200)
        canvas.toggleInteraction()
        canvas.expand()
        #expect(canvas.placement == .expanded)
        canvas.select("b")
        #expect(canvas.placement == .inline)
        #expect(canvas.settings.preset == "Desktop")
        canvas.select("a")
        #expect(canvas.settings.device == Size(width: 844, height: 390))
        #expect(canvas.settings.scale(in: .zero) == 2)
        #expect(!canvas.settings.isInteractive)
        #expect(canvas.settings.split.visibleWidth(1400) > 1200)
    }

    @Test("The preview uses unsaved text and resolves sibling containers")
    func nativePreview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Preview-\(UUID())")
        let sources = root.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = #"struct HUD: View { var body: some View { Panel { Text("Fresh") } } }"#
        let url = sources.appendingPathComponent("HUD.ada")
        try "invalid".write(to: url, atomically: true, encoding: .utf8)
        try """
        struct Panel<Content: View>: View {
            @ViewBuilder let content: () -> Content
            var body: some View { VStack { content() } }
        }
        """.write(to: sources.appendingPathComponent("Panel.ada"), atomically: true, encoding: .utf8)
        let document = EditorTextDocument(id: "hud", title: "HUD.ada", relativePath: "Sources/HUD.ada", absolutePath: url.path, language: .ada, content: source)
        let declaration = try #require(EditorPreviewScanner.declarations(in: source, language: .ada).first)
        let request = EditorAdaScriptPreviewBuildRequest(projectURL: root, document: document, packageModel: nil, declaration: declaration)
        let artifact = try? await EditorAdaScriptPreviewBuilder().build(request)
        let result = try #require(artifact)
        #expect(result.sources.count == 2)
        #expect(result.sources.contains { $0.source == source })
        _ = try AdaScriptView(sources: result.sources, identifier: result.identifier)
        _ = try result.snapshot.makeView(project: root, sources: result.sources)
        #expect(try String(contentsOf: url, encoding: .utf8) == "invalid")
    }

    @Test("The preview resolves a scene's anonymous root and isolates saved gameplay values")
    func scenePreview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Preview-\(UUID())")
        for directory in ["Sources", "Assets", ".ada"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        try #"{"runtime":{"entry":{"scene":"Assets/Main.ascn"}}}"#.write(
            to: root.appendingPathComponent(".ada/project.json"), atomically: true, encoding: .utf8
        )
        try """
        {"entities":[{"components":{
          "AdaUI.UIComponent":{"kind":"script","path":"Sources/HUD.ada",
            "scriptBindings":{"health":{"script":"battle","field":"health"}},
            "scriptActions":{"restart":{"script":"battle","method":"restart"}}},
          "AdaScene.ScriptableComponents":{"scripts":[{"type":"battle","payload":{"health":60}}]}
        }}]}
        """.write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        let code = """
        struct HUD: View {
            let health: Float
            var body: some View {
                if health > 0 { Button("Restart") { restart() } }
            }
        }
        """
        let document = EditorTextDocument(id: "hud", title: "HUD.ada", relativePath: "Sources/HUD.ada", language: .ada, content: code)
        let declaration = try #require(EditorPreviewScanner.declarations(in: code, language: .ada).first)
        let request = EditorAdaScriptPreviewBuildRequest(projectURL: root, document: document, packageModel: nil, declaration: declaration)
        let result = try await EditorAdaScriptPreviewBuilder().build(request)
        #expect(result.snapshot.values["health"] == .number(60))
        #expect(result.snapshot.source.identifier == "HUD")
        _ = try result.snapshot.makeView(project: root, sources: result.sources)
    }

    @Test("Unavailable AdaScript UI declarations stay out of the preview picker")
    func scannerDoesNotAdvertiseUnsupportedViews() {
        let source = "@previewable @view class HUD { func body() { Text(\"Score\"); } }"
        #expect(EditorPreviewScanner.declarations(in: source, language: .ada).isEmpty)
        #expect(!EditorNewFileGroup.adaScript.templates.contains(.uiScript))
    }

    @Test("An explicit legacy preview request reports that UI views are unavailable")
    func legacyBuildFailsClearly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AdaPreview-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = "@view class HUD { func body() { Text(\"Score\"); } }"
        let url = root.appendingPathComponent("HUD.ada")
        try source.write(to: url, atomically: true, encoding: .utf8)
        let document = EditorTextDocument(id: "hud", title: "HUD.ada", relativePath: "HUD.ada", absolutePath: url.path, language: .ada, content: source)
        let request = EditorAdaScriptPreviewBuildRequest(projectURL: root, document: document, packageModel: nil,
            declaration: .init(id: "HUD", title: "HUD", typeName: "HUD", line: 1, kind: .adaScript))
        await #expect(throws: EditorPreviewBuildFailure(message: "AdaUI views in AdaScript are temporarily unavailable.")) {
            try await EditorAdaScriptPreviewBuilder().build(request)
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == source)
    }
}
