@testable import AdaUI
import Math
import Testing

@MainActor
@Suite("Stack measurements during divider motion")
struct AxisMeasurementReuseTests {
    @Test("Repeated invalidations coalesce without skipping a cleaned or newly attached ancestor")
    func repeatedMutationsOfAnEmbeddedControl() {
        let leaf = CountingModifierLeaf(content: EmptyView())
        var root: ViewNode = leaf
        for _ in 0..<48 {
            root = ViewModifierNode(contentNode: root, content: EmptyView())
        }
        let owner = UIContainerView(rootView: EmptyView())
        root.updateViewOwner(owner)
        let previouslyEnabled = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        UILayoutDebugCounters.reset()
        defer {
            UILayoutDebugCounters.reset()
            UILayoutDebugCounters.isEnabled = previouslyEnabled
            withExtendedLifetime(owner) {}
        }

        root.markLayoutClean()
        leaf.markNeedsLayout()
        #expect(root.needsLayoutPass)
        for _ in 0..<32 {
            leaf.markNeedsLayout()
        }
        #expect(UILayoutDebugCounters.snapshot.layoutInvalidations <= 81, "Already dirty ancestors should be visited only once")
        let measurement = ViewNode.nextMeasurementStamp()
        leaf.markNeedsLayout()
        #expect(root.layoutMutationStamp >= measurement)

        root.markLayoutClean()
        ViewNode.withSuppressedLayoutPropagation { leaf.markNeedsLayout() }
        #expect(!root.needsLayoutPass)
        leaf.markNeedsLayout()
        #expect(root.needsLayoutPass)

        let newRoot = ViewModifierNode(contentNode: root, content: EmptyView())
        newRoot.markLayoutClean()
        leaf.markNeedsLayout(propagateToParent: false)
        #expect(!newRoot.needsLayoutPass)
        leaf.markNeedsLayout()
        #expect(newRoot.needsLayoutPass)
    }

    @Test("Transparent modifiers do not forward measurements for a replaced child")
    func modifierReplacement() throws {
        let tester = ViewTester { EmptyView() }
        defer { withExtendedLifetime(tester) {} }
        let owner = try #require(tester.containerView.viewTree.rootNode.contentNode.owner)
        let leaf = CountingModifierLeaf(content: EmptyView())
        let modifier = ViewModifierNode(contentNode: leaf, content: EmptyView())
        modifier.updateViewOwner(owner)
        let proposal = ProposedViewSize(width: 132, height: 28)
        let measured = modifier.sizeThatFits(proposal)
        let child = CountingModifierLeaf(content: EmptyView())
        child.overrideSize = Size(width: 82, height: 12)
        child.updateViewOwner(owner)
        modifier.contentNode = child
        modifier.place(in: .zero, anchor: .topLeading, proposal: proposal, measuredSize: measured)
        #expect(child.frame.size == child.overrideSize)
    }

    @Test("An intrinsic change between two owners discards the old stack measurements")
    func ownerTransition() throws {
        let leaf = CountingModifierLeaf(content: EmptyView())
        leaf.overrideSize = Size(width: 40, height: 22)
        let row = LayoutViewContainerNode(layout: HStackLayout(spacing: 0), content: EmptyView(), nodes: [leaf])
        let proposal = ProposedViewSize(width: 179, height: 30)
        do {
            let first = UIContainerView(rootView: EmptyView())
            row.updateViewOwner(first)
            withExtendedLifetime(first) {
                row.place(in: .zero, anchor: .topLeading, proposal: proposal)
                #expect(row.frame.size == leaf.overrideSize)
            }
        }
        try #require(row.owner == nil)
        leaf.overrideSize = Size(width: 95, height: 27)
        leaf.markNeedsLayout()
        #expect(row.sizeThatFits(proposal) == leaf.overrideSize)
        leaf.overrideSize = Size(width: 61, height: 23)
        leaf.markNeedsLayout()
        let second = UIContainerView(rootView: EmptyView())
        defer { withExtendedLifetime(second) {} }
        row.updateViewOwner(second)
        row.place(in: .zero, anchor: .topLeading, proposal: proposal)
        #expect(row.frame.size == leaf.overrideSize)
        #expect(leaf.frame.size == leaf.overrideSize)
    }

    @Test("An inherited stack keeps one layer of type erasure")
    func inheritedLayoutErasesOnce() {
        let stack = AnyLayout(HStackLayout(spacing: 4))
        var inherited = stack
        for _ in 0..<32 { inherited = AnyLayout(erased: AnyLayout(inherited)) }
        #expect(inherited.layout is HStackLayout)
        #expect(inherited.measuresOnlySubviews)
        #expect(inherited.hasSameValues(as: stack))
        #expect(!inherited.hasSameValues(as: AnyLayout(HStackLayout(spacing: 8))))
    }

    @Test("Replacing the child list discards cached sizes and subview references")
    func replacingStackChildren() throws {
        let tester = ViewTester { EmptyView() }
        defer { withExtendedLifetime(tester) {} }
        let owner = try #require(tester.containerView.viewTree.rootNode.contentNode.owner)
        let first = CountingModifierLeaf(content: EmptyView())
        first.overrideSize = Size(width: 40, height: 22)
        let row = LayoutViewContainerNode(layout: HStackLayout(spacing: 0), content: EmptyView(), nodes: [first])
        row.updateViewOwner(owner)
        let proposal = ProposedViewSize(width: 179, height: 30)
        #expect(row.sizeThatFits(proposal) == first.overrideSize)
        row.place(in: .zero, anchor: .topLeading, proposal: proposal)
        let replacement = CountingModifierLeaf(content: EmptyView())
        replacement.overrideSize = Size(width: 91, height: 24)
        replacement.updateViewOwner(owner)
        row.nodes = [replacement]
        #expect(row.sizeThatFits(proposal) == replacement.overrideSize)
        row.place(in: .zero, anchor: .topLeading, proposal: proposal)
        #expect(replacement.frame.size == replacement.overrideSize)
    }

    @Test("Transparent modifiers forward one measurement down a deep chain")
    func measuredModifierChainPlacesItsChildOnce() throws {
        let tester = ViewTester { EmptyView() }
        let owner = try #require(tester.containerView.viewTree.rootNode.contentNode.owner)
        defer { withExtendedLifetime(tester) {} }
        let leaf = CountingModifierLeaf(content: EmptyView())
        var parent: ViewNode = leaf
        for _ in 0..<18 {
            parent = ViewModifierNode(contentNode: parent, content: EmptyView())
        }
        parent.updateViewOwner(owner)
        let proposal = ProposedViewSize(width: 132, height: 28)
        parent.place(in: .zero, anchor: .topLeading, proposal: proposal)
        #expect(leaf.calls == 1)
        #expect(leaf.frame.size == Size(width: 132, height: 28))
        leaf.overrideSize = Size(width: 92, height: 18)
        leaf.markNeedsLayout()
        parent.place(in: .zero, anchor: .topLeading, proposal: proposal)
        #expect(leaf.frame.size == leaf.overrideSize)
        #expect(parent.frame.size == leaf.overrideSize)
        #expect(leaf.calls <= 3)
    }

    @Test("Resizing a row only changes its spacer when both labels still fit")
    func rowKeepsIntrinsicProbes() throws {
        let start = AxisProbeMetrics()
        let end = AxisProbeMetrics()
        let tester = ViewTester {
            HStack(spacing: 0) {
                AxisProbe(metrics: start)
                Spacer()
                AxisProbe(metrics: end)
            }
        }
        let left = try #require(start.node)
        let right = try #require(end.node)
        start.calls = 0
        start.priorityReads = 0
        end.calls = 0
        for width in 240...320 {
            tester.containerView.frame.size = Size(width: Float(width), height: 600)
            tester.performLayout()
            #expect(left.frame.minX == 0)
            #expect(right.frame.maxX == Float(width))
        }
        #expect(start.calls <= 4)
        #expect(end.calls <= 4)
        #expect(start.priorityReads == 0)

        start.size = Size(width: 115, height: 18)
        left.markNeedsLayout()
        tester.performLayout()
        #expect(left.frame.size == start.size)
        #expect(right.frame.maxX == 320)
    }

    @Test("Resizing a column keeps its header and footer measurements")
    func columnKeepsIntrinsicProbes() throws {
        let header = AxisProbeMetrics()
        let footer = AxisProbeMetrics()
        let tester = ViewTester {
            VStack(spacing: 0) {
                AxisProbe(metrics: header)
                Spacer()
                AxisProbe(metrics: footer)
            }
        }
        let top = try #require(header.node)
        let bottom = try #require(footer.node)
        header.calls = 0
        header.priorityReads = 0
        footer.calls = 0
        for height in 240...320 {
            tester.containerView.frame.size = Size(width: 800, height: Float(height))
            tester.performLayout()
            #expect(top.frame.minY == 0)
            #expect(bottom.frame.maxY == Float(height))
        }
        #expect(header.calls <= 4)
        #expect(footer.calls <= 4)
        #expect(header.priorityReads == 0)
    }

    @Test("A leaf invalidation between measurement and placement discards old proposals")
    func leafChangeBetweenProbes() throws {
        let metrics = AxisProbeMetrics()
        let tester = ViewTester {
            HStack(spacing: 0) {
                AxisProbe(metrics: metrics)
                Spacer()
            }
        }
        let leaf = try #require(metrics.node)
        let row = try #require(leaf.parent)
        let first = row.sizeThatFits(.init(width: 203, height: 61))
        #expect(first.height == metrics.size.height)
        metrics.size = Size(width: 96, height: 40)
        leaf.markNeedsLayout()
        let second = row.sizeThatFits(.init(width: 203, height: 61))
        #expect(second.height == metrics.size.height)
        #expect(row.sizeThatFits(.zero).width >= metrics.size.width)
        tester.performLayout()
        #expect(leaf.frame.size == metrics.size)
    }
}

@MainActor
private final class AxisProbeMetrics {
    var calls = 0
    var priorityReads = 0
    var size = Size(width: 60, height: 20)
    weak var node: AxisProbeNode?
}

private struct AxisProbe: View, ViewNodeBuilder {
    let metrics: AxisProbeMetrics
    var body: Never { fatalError("The test builds its node directly") }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = AxisProbeNode(content: self)
        metrics.node = node
        node.updateEnvironment(context.environment)
        return node
    }
}

private final class AxisProbeNode: ViewNode {
    private let metrics: AxisProbeMetrics

    init(content: AxisProbe) {
        metrics = content.metrics
        super.init(content: content)
    }

    override var layoutPriority: Double {
        metrics.priorityReads += 1
        return 0
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        metrics.calls += 1
        return metrics.size
    }
}

private final class CountingModifierLeaf: ViewNode {
    var calls = 0
    var overrideSize: Size?

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        calls += 1
        return overrideSize ?? proposal.replacingUnspecifiedDimensions()
    }
}
