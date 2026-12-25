@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite("Scene View toolbar")
struct EditorViewportToolbarTests {
    @Test
    func actionHelpTracksHoveredButton() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            let app = AppWorlds(main: World(name: "EditorSceneViewportPillTests"))
            RenderWorldPlugin().setup(in: app)
        }
        let content = try EditorSceneModel.default(projectName: "Pill").encodedYAML()
        let document = EditorSceneDocument(
            id: "scene:pill",
            title: "Pill.ascn",
            relativePath: "Assets/Scenes/Pill.ascn",
            absolutePath: nil,
            content: content,
            lastSavedContent: content,
            isReadOnly: false,
            sceneModel: EditorSceneFileLoader.model(from: content),
            errorMessage: nil,
            isDirty: false,
            statusMessage: nil,
            loadSummary: EditorSceneFileLoader.summary(from: content)
        )
        let container = UIContainerView(
            rootView: EditorSceneViewportView(
                document: document,
                resourceRootURL: nil,
                inspectorViewModel: EditorInspectorSidebarViewModel(),
                playModeState: .editing,
                playRuntime: nil,
                onEntitySelected: nil,
                onPlay: nil,
                onStop: nil,
                onDocumentChanged: { _ in },
                initialDisplayMode: .threeD
            )
        )
        container.frame = Rect(x: 0, y: 0, width: 900, height: 600)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        let prefix = "AdaEditor.SceneViewport."
        _ = try container.uiTapNode(matching: .accessibilityIdentifier(prefix + "Control.3D"))
        for _ in 0..<4 {
            await Task.yield()
            container.layoutIfNeeded()
        }
        let terrain = try container.uiNode(matching: .accessibilityIdentifier(prefix + "Terrain")).absoluteFrame
        let bones = try container.uiNode(matching: .accessibilityIdentifier(prefix + "Bones")).absoluteFrame
        #expect(bones.width <= 44)
        for (frame, tool) in [(terrain, "Terrain"), (bones, "Bones")] {
            let center = Point(frame.midX, frame.midY)
            container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: center, phase: .changed, modifierKeys: [], time: 0))
            for _ in 0..<4 {
                await Task.yield()
                container.layoutIfNeeded()
            }
            let tip = try container.uiNode(matching: .accessibilityIdentifier(prefix + tool + ".Tooltip")).absoluteFrame
            #expect(tip.width > frame.width)
            #expect(tip.minX >= 0 && tip.maxX <= container.bounds.width)
            #expect(tip.minY >= frame.maxY)
        }
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier(prefix + "Terrain.Tooltip")).isEmpty)
    }
}
