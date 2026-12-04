@testable import AdaPlatform
@testable import AdaUI
import Math
import Testing

/// Counts use the process-wide `UILayoutDebugCounters`, so these tests require serial execution, as in CI.
@MainActor
@Suite("UI tree update scope", .serialized)
struct UITreeUpdateScopeTests {
    init() async throws {
        try Application.prepareForTest()
    }

    private final class UpdateModel {
        var value = "initial"
        var showsField = true
    }

    private func staticRowsWithField(_ box: UpdateModel, rows: Int = 200) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                Text("Row \(index)")
                    .padding(1)
                    .frame(height: 4)
            }
            if box.showsField {
                TextField("Field", text: Binding(get: { box.value }, set: { box.value = $0 }))
                    .frame(width: 100, height: 20)
                    .accessibilityIdentifier("tree-update-field")
            }
        }
    }

    private func updateVisits<Content: View>(_ tester: ViewTester<Content>) -> Int {
        let wasEnabled = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = wasEnabled }
        UILayoutDebugCounters.reset()
        tester.containerView.update(1.0 / 60.0)
        return UILayoutDebugCounters.snapshot.updateVisits
    }

    @Test
    func perFrameUpdateSkipsSubtreesWithoutTickingNodes() {
        let box = UpdateModel()
        let tester = ViewTester(rootView: staticRowsWithField(box)).setSize(Size(width: 200, height: 1200)).performLayout()

        // Only the path to the text field needs a per-frame update, not the 200 static rows.
        #expect(updateVisits(tester) < 30)
    }

    @Test
    func tickingNodesStillReceiveUpdates() throws {
        let box = UpdateModel()
        let tester = ViewTester(rootView: staticRowsWithField(box)).setSize(Size(width: 200, height: 1200)).performLayout()
        let field = try #require(fieldNode(in: tester))

        // A text field reads its binding each frame, so a changed external value appears without a rebuild.
        box.value = "external"
        tester.containerView.update(1.0 / 60.0)

        #expect(field.text == "external")
    }

    @Test
    func insertedAndRemovedTickingNodesUpdateTheSkippedSubtrees() throws {
        let box = UpdateModel()
        box.showsField = false
        let tester = ViewTester(rootView: staticRowsWithField(box)).setSize(Size(width: 200, height: 1200)).performLayout()
        #expect(updateVisits(tester) < 5)

        box.showsField = true
        tester.containerView.updateRootView(staticRowsWithField(box))
        tester.performLayout()
        let field = try #require(fieldNode(in: tester))
        box.value = "after insertion"
        tester.containerView.update(1.0 / 60.0)
        #expect(field.text == "after insertion")

        box.showsField = false
        tester.containerView.updateRootView(staticRowsWithField(box))
        tester.performLayout()
        #expect(updateVisits(tester) < 5)
    }

    private func fieldNode<Content: View>(in tester: ViewTester<Content>) -> TextFieldViewNode? {
        var node: ViewNode? = tester.findNodeByAccessibilityIdentifier("tree-update-field")
        while let modifier = node as? ViewModifierNode {
            node = modifier.contentNode
        }
        if let field = node as? TextFieldViewNode {
            return field
        }
        return node.flatMap { findField(in: $0) }
    }

    private func findField(in node: ViewNode) -> TextFieldViewNode? {
        if let field = node as? TextFieldViewNode {
            return field
        }
        if let modifier = node as? ViewModifierNode {
            return findField(in: modifier.contentNode)
        }
        if let container = node as? ViewContainerNode {
            for child in container.nodes {
                if let field = findField(in: child) {
                    return field
                }
            }
        }
        return nil
    }
}
