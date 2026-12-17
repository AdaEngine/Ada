import AdaInput
@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
@Suite(.serialized)
struct TextEditorScrollInteractionTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test(arguments: [false, true])
    func reconciliationKeepsScrolledViewport(wrapsLines: Bool) throws {
        var text = (0..<80).map { "Source row \($0)" }.joined(separator: "\n")
        var interaction = TextEditorSourceInteraction()
        interaction.lineAnnotations = (0..<80).map { .init(id: $0, line: $0) }
        let tester = ViewTester {
            TextEditor(text: Binding(get: { text }, set: { text = $0 }), sourceInteraction: interaction, wrapsLines: wrapsLines)
        }.setSize(Size(width: 350, height: 150)).performLayout()
        let editor = try #require(tester.sendMouseEvent(at: Point(100, 25), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 25), phase: .ended)
        let scroll = try #require(editor.nearestScrollView())
        let selection = editor.selectionRange

        tester.sendMouseEvent(at: Point(120, 65), button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -4))
        let userOffset = scroll.contentOffset.y
        try #require(userOffset > 0)

        // Studio reconciles the editor when visible reference label positions change.
        tester.invalidateContent().performLayout()

        #expect(scroll.contentOffset.y == userOffset)
        #expect(editor.selectionRange == selection)
        #expect(editor.isFocused)
    }

    @Test
    func referenceButtonLetsWheelThroughAndRemainsClickable() throws {
        var clicked = 0
        let tester = ViewTester {
            ScrollView {
                Color.clear.frame(width: 300, height: 800)
            }
            .accessibilityIdentifier("Scroll")
            .overlay {
                Button(action: { clicked += 1 }) { Text("2 references").frame(width: 140, height: 30) }
            }
        }.setSize(Size(width: 300, height: 140)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let label = Point(150, 70)
        tester.sendMouseEvent(at: label, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -1))
        #expect(scroll.contentOffset.y == 100)
        tester.sendMouseEvent(at: label, phase: .began)
        tester.sendMouseEvent(at: label, phase: .ended)
        #expect(clicked == 1)
    }

    @Test
    func draggingThumbPreservesSelectionAndFocus() throws {
        let text = (0..<80).map { "Source row \($0)" }.joined(separator: "\n")
        let tester = ViewTester {
            TextEditor(text: .constant(text), showsScrollIndicators: true)
        }.setSize(Size(width: 350, height: 150)).performLayout()
        let editor = try #require(tester.sendMouseEvent(at: Point(100, 25), phase: .began) as? TextEditorViewNode)
        tester.sendMouseEvent(at: Point(100, 25), phase: .ended)
        editor.selectionAnchor = 0
        editor.selectionHead = 6
        let scroll = try #require(editor.nearestScrollView())
        let thumb = try #require(scroll.scrollIndicatorRects.first)
        let point = scroll.visualAbsoluteFrame().origin + Point(thumb.midX, thumb.midY)
        let end = Point(point.x, 145)

        tester.sendMouseEvent(at: point, phase: .began)
        tester.sendMouseEvent(at: end, phase: .changed)
        tester.sendMouseEvent(at: end, phase: .ended)

        #expect(scroll.contentOffset.y > 0)
        #expect(editor.selectionRange == 0..<6)
        #expect(editor.isFocused)
    }
}
