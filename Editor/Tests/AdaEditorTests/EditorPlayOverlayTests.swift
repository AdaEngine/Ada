@_spi(Internal) @testable import AdaApp
@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Editor Play overlays", .serialized)
struct EditorPlayOverlayTests {
    @Test("Scene Play composes UI overlays into the game frame")
    func scenePlayInstallsTheOverlayPass() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("EditorPlayOverlay-\(UUID().uuidString)")
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets.appendingPathComponent("Scenes"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = EditorSceneModel(scene: .init(id: "Hud", name: "Hud"), entities: [])
        let content = try model.encodedYAML()
        let url = assets.appendingPathComponent("Scenes/Hud.ascn")
        try content.write(to: url, atomically: true, encoding: .utf8)
        let document = EditorSceneDocument(
            id: "overlay",
            title: "Hud.ascn",
            relativePath: "Assets/Scenes/Hud.ascn",
            absolutePath: url.path,
            content: content,
            lastSavedContent: content,
            sceneModel: model,
            errorMessage: nil,
            isDirty: false,
            statusMessage: nil,
            loadSummary: .empty
        )
        let viewport = EditorSceneViewportView(
            document: document,
            resourceRootURL: assets,
            inspectorViewModel: EditorInspectorSidebarViewModel(),
            playModeState: .playing(sceneDocumentID: document.id, title: document.title),
            playRuntime: nil,
            onEntitySelected: nil,
            onPlay: nil,
            onStop: nil,
            onDocumentChanged: { _ in }
        )
        var app = AppWorlds(main: World(name: "Play overlay"))
        app.addPlugin(MainSchedulerPlugin())
        viewport.configurePlayWorld(&app)
        try await app.build()

        let renderWorld = try #require(app.getSubworldBuilder(by: .renderWorld)?.main)
        let graph = try #require(renderWorld.getResource(RenderGraph.self))
        #expect(graph.makeSnapshot(includeSubgraphs: false).nodes.contains { $0.label == "ViewportUIOverlay" })
    }
}
