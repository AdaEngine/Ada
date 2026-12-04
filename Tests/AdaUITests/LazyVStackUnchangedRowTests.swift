@_spi(AdaEngine) @testable import AdaUI
import Math
import Testing

@MainActor
extension LazyVStackTests {
    private struct Row: Equatable {
        var id: Int
        var label: String
    }

    /// Records each row the stack builds. A kept row is not built again.
    private final class RowBuilds {
        var ids: [Int] = []
    }

    private func unchangedRowList(_ rows: [Row], builds: RowBuilds) -> some View {
        ScrollView(.vertical) {
            LazyVStack(rows, id: \.id, spacing: 0, rowHeight: { _ in 24 }, overscan: 0) { row in
                let _ = builds.ids.append(row.id)
                Text(row.label).frame(height: 24).accessibilityIdentifier("row-\(row.id)-\(row.label)")
            }
            .reusingUnchangedRows()
        }
    }

    private func rows(_ labels: [Int: String] = [:], ids: [Int] = Array(0..<10)) -> [Row] {
        ids.map { Row(id: $0, label: labels[$0] ?? "row") }
    }

    @Test
    func unchangedRowsAreNotRebuiltWhileChangedRowsAre() throws {
        let builds = RowBuilds()
        let tester = ViewTester(rootView: unchangedRowList(rows(), builds: builds))
            .setSize(Size(width: 120, height: 120))
            .performLayout()
        #expect(builds.ids.contains(1))

        builds.ids.removeAll()
        tester.containerView.updateRootView(unchangedRowList(rows([2: "changed"]), builds: builds))
        tester.performLayout()

        #expect(builds.ids == [2])
        #expect(tester.findNodeByAccessibilityIdentifier("row-1-row") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("row-2-changed") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("row-2-row") == nil)
    }

    @Test
    func insertedRowsAboveDoNotRebuildUnchangedRows() throws {
        let builds = RowBuilds()
        let tester = ViewTester(rootView: unchangedRowList(rows(ids: [1, 2, 3]), builds: builds))
            .setSize(Size(width: 120, height: 120))
            .performLayout()

        builds.ids.removeAll()
        tester.containerView.updateRootView(unchangedRowList(rows([3: "moved"], ids: [0, 1, 2, 3]), builds: builds))
        tester.performLayout()

        #expect(builds.ids.sorted() == [0, 3])
        #expect(tester.findNodeByAccessibilityIdentifier("row-0-row") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("row-3-moved") != nil)
    }
}
