@testable import AdaUI
import Testing

@Suite("Text editor annotation rows")
struct TextEditorAnnotationLayoutTests {
    @Test func annotationsKeepLogicalSourceRows() {
        let layout = TextEditorAnnotationLayout(
            sourceLines: [0, 0, 1, 4],
            annotations: [
                TextEditorLineAnnotation(id: 1, line: 0),
                TextEditorLineAnnotation(id: 2, line: 2),
                TextEditorLineAnnotation(id: 3, line: 4),
            ]
        )

        #expect(layout.rows.count == 6)
        #expect(layout.sourceRows == [1, 2, 3, 5])
        #expect(layout.sourceRow(at: 0, includeAnnotationRows: false) == nil)
        #expect(layout.sourceRow(at: 0, includeAnnotationRows: true) == 0)
        #expect(layout.sourceRow(at: 4, includeAnnotationRows: true) == 3)
    }
}
