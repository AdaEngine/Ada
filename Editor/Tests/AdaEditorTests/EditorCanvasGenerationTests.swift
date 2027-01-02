@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Canvas generation")
@MainActor
struct EditorCanvasGenerationTests {
    @Test func mountedCanvasCanCreateA3DGenerationCard() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CanvasGenerate-\(UUID().uuidString).canvas")
        try Data(EditorCanvasDocument.emptyContents.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = EditorCanvasDocumentModel(url: url)
        let root = UIContainerView(rootView: EditorCanvasBoardView(model: model))
        root.frame = Rect(x: 0, y: 0, width: 1200, height: 800)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func settle() async {
            for _ in 0..<18 {
                await Task.yield()
                root.update(1 / 60)
                root.layoutIfNeeded()
            }
        }

        await settle()
        let add = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.AddElements")).absoluteFrame
        for phase in [MouseEvent.Phase.began, .ended] {
            root.onMouseEvent(.init(
                window: .empty,
                button: .left,
                mousePosition: Point(add.midX, add.midY),
                phase: phase,
                modifierKeys: [],
                time: 0
            ))
        }
        await settle()
        let duplicate = try? root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.AddGenerator.model"))
        try #require(duplicate == nil, "Canvas must show a single 3D Model action.")
        let action = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.Add.model")).absoluteFrame
        for phase in [MouseEvent.Phase.began, .ended] {
            root.onMouseEvent(.init(window: .empty, button: .left, mousePosition: Point(action.midX, action.midY), phase: phase, modifierKeys: [], time: 0))
        }
        await settle()
        let card = try #require(model.selectedNote)
        #expect(card.type == .model)
        #expect(card.assetPath == nil)
        _ = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.GenerationPrompt.\(card.id)"))
    }
}
