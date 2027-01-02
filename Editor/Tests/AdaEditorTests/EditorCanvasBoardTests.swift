@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Canvas board controls")
@MainActor
struct EditorCanvasBoardTests {
    @Test func mountedBoardOffersInlineEditingAndVisibleZoomControls() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CanvasControls-\(UUID().uuidString).canvas")
        try Data("""
            {"version":1,"nodes":[{"id":"note","text":"Earlier note","x":100,"y":100}]}
            """.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = EditorCanvasDocumentModel(url: url)
        let root = UIContainerView(rootView: EditorCanvasBoardView(model: model))
        root.frame = Rect(x: 0, y: 0, width: 1200, height: 800)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func settle() async {
            for _ in 0..<12 {
                await Task.yield()
                root.update(1 / 60)
                root.layoutIfNeeded()
            }
        }

        await settle()
        let addButton = try? root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.AddElements"))
        try #require(addButton != nil, "Canvas must show an Add elements control.")
        let note = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.NoteText.note")).absoluteFrame
        let zoomIn = try root.uiNode(matching: .accessibilityIdentifier("AdaEditor.ProjectCanvas.ZoomIn")).absoluteFrame
        #expect(note.minY > 100)
        #expect(note.height > 70)
        for phase in [MouseEvent.Phase.began, .ended] {
            root.onMouseEvent(.init(
                window: .empty,
                button: .left,
                mousePosition: Point(zoomIn.midX, zoomIn.midY),
                phase: phase,
                modifierKeys: [],
                time: 0
            ))
        }
        await settle()
        #expect(model.canvas.zoom > 1)
        #expect(model.document?.nodes.first?.text == "Earlier note")
    }
}
