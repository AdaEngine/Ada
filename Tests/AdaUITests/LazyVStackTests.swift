//
//  LazyVStackTests.swift
//  AdaEngine
//

import AdaInput
@testable import AdaPlatform
@_spi(AdaEngine) @testable import AdaUI
@testable import AdaUtils
import Math
import Testing

private struct LazyVStackEnvironmentCounterKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

extension EnvironmentValues {
    var lazyVStackEnvironmentCounter: Int {
        get { self[LazyVStackEnvironmentCounterKey.self] }
        set { self[LazyVStackEnvironmentCounterKey.self] = newValue }
    }
}

@MainActor
extension LazyVStackTests {
    @Test("An empty gap between rows mounts nothing and keeps scroll targets", arguments: [true, false])
    func stackInRowSpacingIsEmpty(knownHeight: Bool) throws {
        let rowHeight: ((Int) -> Float)? = knownHeight ? { _ in 24 } : nil
        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack(0..<1_000, id: \.self, spacing: 500, estimatedRowHeight: 24, rowHeight: rowHeight, overscan: 0) { index in
                    EmptyView().frame(width: 100, height: 24).accessibilityIdentifier("spaced-\(index)")
                }
            }
        }.setSize(Size(width: 120, height: 120)).performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        let first = try #require(tester.findNodeByAccessibilityIdentifier("spaced-0"))
        try #require(scroll.scrollToVisibleRect(Rect(x: 0, y: 200, width: 10, height: 120), in: first))
        try #require(scroll.contentOffset.y == 200)
        #expect(tester.findNodeByAccessibilityIdentifier("spaced-0") == nil)
        #expect(tester.findNodeByAccessibilityIdentifier("spaced-1") == nil)
        scroll.scrollToViewNodeIfFoundIt(1, anchor: .top)
        #expect(scroll.contentOffset.y == 524)
        #expect(tester.findNodeByAccessibilityIdentifier("spaced-1") != nil)
    }

    @Test("Collapsed rows with explicit heights do not mount until expanded")
    func collapsedRowsStayUnmounted() throws {
        final class Builds {
            var rowBuilds = 0
        }
        let builds = Builds()
        func list(height: Float) -> some View {
            ScrollView(.vertical) {
                LazyVStack(0..<1_000, id: \.self, spacing: 0, rowHeight: { _ in height }, overscan: 0) { index in
                    builds.rowBuilds += 1
                    return EmptyView().frame(width: 100, height: height).accessibilityIdentifier("expanded-\(index)")
                }
            }
        }

        let tester = ViewTester(rootView: list(height: 0)).setSize(Size(width: 120, height: 120)).performLayout()
        #expect(builds.rowBuilds == 0)
        tester.containerView.updateRootView(list(height: 24))
        tester.performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scroll.scrollToViewNodeIfFoundIt(900, anchor: .top)
        #expect(tester.findNodeByAccessibilityIdentifier("expanded-900") != nil)
        #expect(scroll.contentOffset.y == 21_600)
    }

    @Test("Fractional row sizes keep the last scroll target aligned to the content edge", arguments: [true, false])
    func fractionalRowsReachBottom(knownHeight: Bool) throws {
        let rowHeight: ((Int) -> Float)? = knownHeight ? { _ in 24.2 } : nil
        let stack = LazyVStack(0..<10_000, id: \.self, spacing: 0.2, estimatedRowHeight: 24.2, rowHeight: rowHeight) { _ in
            EmptyView().frame(width: 100, height: 24.2)
        }
        let node = LazyVStackNode(content: stack)
        let size = node.sizeThatFits(ProposedViewSize(width: 100, height: nil))
        let last = try #require(node.estimatedFrameForScrollTarget(id: 9_999))
        #expect(abs(size.height - 243_999.8) < 0.05)
        #expect(abs(last.maxY - size.height) < 0.05)
    }

    @Test("Warm scroll targets and repeated measurements do not hash the offscreen prefix", arguments: [true, false])
    func warmScrollWorkIsBounded(knownHeight: Bool) throws {
        final class Hashes {
            var count = 0
        }
        struct Key: Hashable {
            let value: Int
            let hashes: Hashes

            static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }

            func hash(into hasher: inout Hasher) {
                hashes.count += 1
                hasher.combine(value)
            }
        }

        let hashes = Hashes()
        let rows = (0..<4_096).map { Key(value: $0, hashes: hashes) }
        let rowHeight: ((Key) -> Float)? = knownHeight ? { _ in 24 } : nil
        let stack = LazyVStack(rows, id: \.self, spacing: 2, estimatedRowHeight: 24, rowHeight: rowHeight, overscan: 1) { _ in
            EmptyView().frame(width: 100, height: 24)
        }
        let node = LazyVStackNode(content: stack)
        let id = AnyHashable(rows[4_000])
        let proposal = ProposedViewSize(width: 100, height: nil)
        node.place(in: .zero, anchor: .topLeading, proposal: proposal, measuredSize: Size(width: 100, height: 120))
        let original = node.sizeThatFits(proposal)
        let initial = try #require(node.estimatedFrameForScrollTarget(id: id))
        #expect(initial.origin.y == 104_000)
        #expect(original.height == 106_494)
        hashes.count = 0
        for _ in 0..<4 {
            #expect(node.sizeThatFits(proposal) == original)
            #expect(node.estimatedFrameForScrollTarget(id: id) == initial)
        }
        #expect(hashes.count < 64)
    }

    @Test("Shrinking a scrolled list never mounts the whole filtered result", arguments: [true, false])
    func shrinkingListBoundsRowBuilds(knownHeight: Bool) throws {
        final class Builds {
            var count = 0
        }
        let builds = Builds()
        let rowHeight: ((Int) -> Float)? = knownHeight ? { _ in 24 } : nil
        func list(_ count: Int) -> some View {
            ScrollView(.vertical) {
                LazyVStack(0..<count, id: \.self, spacing: 0, estimatedRowHeight: 24, rowHeight: rowHeight, overscan: 1) { index in
                    builds.count += 1
                    return EmptyView().frame(width: 100, height: 24).accessibilityIdentifier("filtered-\(index)")
                }
            }
        }

        let tester = ViewTester(rootView: list(10_000)).setSize(Size(width: 120, height: 120)).performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scroll.scrollToViewNodeIfFoundIt(9_500, anchor: .top)
        try #require(tester.findNodeByAccessibilityIdentifier("filtered-9500") != nil)
        builds.count = 0
        tester.containerView.updateRootView(list(2_000))
        tester.performLayout()

        #expect(builds.count <= 10, "A five-row viewport must not build the entire filtered list while its offset clamps")
        #expect(scroll.contentOffset.y == 47_880)
        #expect(tester.findNodeByAccessibilityIdentifier("filtered-1999") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("filtered-9500") == nil)
        scroll.scrollToViewNodeIfFoundIt(0, anchor: .top)
        #expect(tester.findNodeByAccessibilityIdentifier("filtered-0") != nil)
    }

    @Test("A fully scrolled-away stack detaches its rows and still resolves targets", arguments: [true, false])
    func stackAboveVisibleFooterHasNoMountedRows(knownHeight: Bool) throws {
        let rowHeight: ((Int) -> Float)? = knownHeight ? { _ in 24 } : nil
        let tester = ViewTester {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    LazyVStack(0..<200, id: \.self, spacing: 0, estimatedRowHeight: 24, rowHeight: rowHeight, overscan: 0) { index in
                        EmptyView().frame(width: 100, height: 24).accessibilityIdentifier("above-footer-\(index)")
                    }
                    EmptyView().frame(height: 240).id("footer")
                }
            }
        }.setSize(Size(width: 120, height: 120)).performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scroll.scrollToViewNodeIfFoundIt("footer", anchor: .bottom)
        try #require(scroll.contentOffset.y > 4_800)
        #expect(tester.findNodeByAccessibilityIdentifier("above-footer-0") == nil)
        #expect(tester.findNodeByAccessibilityIdentifier("above-footer-199") == nil)
        scroll.scrollToViewNodeIfFoundIt(120, anchor: .top)
        #expect(tester.findNodeByAccessibilityIdentifier("above-footer-120") != nil)
    }
}

@MainActor
struct LazyVStackTests {
    @Test
    func unchangedKnownRowsKeepMeasurementsUntilAProposalOrDescendantChanges() throws {
        let measurements = LazyVStackMeasurementRecorder()
        func list(height: Float = 24, ids: [Int] = [1, 2, 3]) -> some View {
            LazyVStack(ids, id: \.self, spacing: 0, rowHeight: { _ in height }) { _ in
                LazyVStackMeasuredRow(measurements: measurements)
            }
            .reusingUnchangedRows()
        }

        let tester = ViewTester(rootView: list()).setSize(Size(width: 120, height: 140)).performLayout()
        let root = tester.containerView.viewTree.rootNode
        let first = try #require(root.findNodeById(AnyHashable(1)) as? IDViewNodeModifier)
        let stack = try #require(first.parent)
        try #require(!stack.needsLayoutPass)
        try #require(!measurements.proposals.isEmpty)
        let stamp = ViewNode.nextMeasurementStamp()
        measurements.proposals.removeAll()
        tester.containerView.updateRootView(list())
        tester.performLayout()
        #expect(stack.layoutMutationStamp < stamp)
        #expect(measurements.proposals.isEmpty)

        stack.markNeedsLayout()
        tester.performLayout()
        #expect(measurements.proposals.isEmpty)
        first.contentNode.markNeedsLayout()
        tester.performLayout()
        #expect(!measurements.proposals.isEmpty)
        #expect(!first.contentNode.needsLayoutPass)
        measurements.proposals.removeAll()

        tester.containerView.updateRootView(list(height: 32, ids: [2, 1, 3]))
        tester.performLayout()
        #expect(root.findNodeById(AnyHashable(1)) === first)
        #expect(first.frame.minY == 32)
        #expect(first.frame.height == 32)
        #expect(measurements.proposals.contains { $0.height == 32 })

        measurements.proposals.removeAll()
        tester.setSize(Size(width: 160, height: 140)).performLayout()
        #expect(first.frame.width == 160)
        #expect(measurements.proposals.contains { $0.width == 160 })
    }

    @Test(arguments: [true, false])
    func knownRowsOnlyMeasureForPlacement(knownHeight: Bool) {
        let measurements = LazyVStackMeasurementRecorder()
        let rowHeight: ((Int) -> Float)? = knownHeight ? { _ in 24 } : nil
        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack([0], id: \.self, rowHeight: rowHeight) { _ in
                    LazyVStackMeasuredRow(measurements: measurements)
                }
            }
        }.setSize(Size(width: 120, height: 140)).performLayout()

        #expect(measurements.proposals.contains { $0.height == 24 })
        #expect(measurements.proposals.contains { $0.height == nil } == !knownHeight)
        #expect(tester.containerView.viewTree.rootNode.findNodeById(AnyHashable(0))?.frame.height == 24)
    }

    @Test("Known animated heights include offscreen and zero-height rows in scroll geometry")
    func knownHeightsDriveOffscreenScrollTargets() throws {
        let state = LazyVStackDynamicHeightState()
        state.expandedHeight = 0
        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack(
                    Array(0..<500),
                    id: \.self,
                    spacing: 0,
                    estimatedRowHeight: 20,
                    rowHeight: { $0 == 0 ? state.expandedHeight : 20 }
                ) { item in
                    EmptyView().frame(width: 120, height: item == 0 ? state.expandedHeight : 20)
                        .accessibilityIdentifier("known-\(item)")
                }
            }
        }.setSize(Size(width: 120, height: 140)).performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scroll.scrollToViewNodeIfFoundIt(300, anchor: .top)
        #expect(scroll.contentOffset.y == 5_980)
        #expect(tester.findNodeByAccessibilityIdentifier("known-300") != nil)
        state.expandedHeight = 100
        tester.invalidateContent().performLayout()
        scroll.scrollToViewNodeIfFoundIt(300, anchor: .top)
        #expect(scroll.contentOffset.y == 6_080)
    }

    @Test(arguments: [Float(5), -5])
    func scrollTargetTracksReorderedRowsWithKnownHeights(spacing: Float) throws {
        var items = Array(0..<100)
        let makeRoot = {
            ScrollView(.vertical) {
                LazyVStack(
                    items,
                    id: \.self,
                    spacing: spacing,
                    estimatedRowHeight: 24,
                    rowHeight: { $0 == 0 ? 40 : 24 }
                ) { item in
                    EmptyView().frame(width: 100, height: item == 0 ? 40 : 24)
                        .accessibilityIdentifier("reordered-\(item)")
                }
            }
        }
        let tester = ViewTester(rootView: makeRoot()).setSize(Size(width: 120, height: 140)).performLayout()
        let scroll = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scroll.scrollToViewNodeIfFoundIt(60, anchor: .top)
        #expect(scroll.contentOffset.y == 60 * (24 + spacing) + 16)
        items.swapAt(0, 60)
        tester.containerView.updateRootView(makeRoot())
        tester.performLayout()
        scroll.scrollToViewNodeIfFoundIt(0, anchor: .top)
        #expect(scroll.contentOffset.y == 60 * (24 + spacing))
        #expect(tester.findNodeByAccessibilityIdentifier("reordered-0") != nil)
    }

    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func lazyVStackBuildsOnlyVisibleRows() {
        final class BuildCounter {
            var count = 0
        }

        struct LargeList: View {
            let counter: BuildCounter
            let items = Array(0..<10_000)

            var body: some View {
                ScrollView(.vertical) {
                    LazyVStack(items, id: \.self, estimatedRowHeight: 24, overscan: 4) { item in
                        row(item)
                    }
                }
                .frame(width: 120, height: 120)
            }

            private func row(_ item: Int) -> some View {
                counter.count += 1
                return EmptyView()
                    .frame(width: 100, height: 24)
                    .accessibilityIdentifier("row-\(item)")
            }
        }

        let counter = BuildCounter()
        _ = ViewTester {
            LargeList(counter: counter)
        }

        #expect(counter.count < 100)
    }

    @Test
    func lazyVStackReusesRowsWhoseStableIDsRepresentTheirContent() {
        final class BuildCounter {
            var count = 0
        }

        final class ListState {
            var items = [0, 1, 2]
        }

        struct StableList: View {
            let state: ListState
            let counter: BuildCounter

            var body: some View {
                ScrollView(.vertical) {
                    LazyVStack(
                        state.items,
                        id: \.self,
                        estimatedRowHeight: 24,
                        overscan: 2,
                        reuseRowsWithStableIDs: true
                    ) { item in
                        counter.count += 1
                        return Text("Row \(item)")
                            .frame(width: 100, height: 24)
                    }
                }
                .frame(width: 120, height: 120)
            }
        }

        let state = ListState()
        let counter = BuildCounter()
        let tester = ViewTester {
            StableList(state: state, counter: counter)
        }
        .setSize(Size(width: 120, height: 120))
        .performLayout()
        let initialBuildCount = counter.count

        tester.invalidateContent().performLayout()
        #expect(counter.count == initialBuildCount)

        state.items[1] = 10
        tester.invalidateContent().performLayout()
        #expect(counter.count == initialBuildCount + 1)
    }

    @Test
    func lazyVStackUpdatesVisibleRowsWhenScrolled() throws {
        struct LargeList: View {
            let items = Array(0..<1_000)

            var body: some View {
                ScrollView(.vertical) {
                    LazyVStack(items, id: \.self, estimatedRowHeight: 32, overscan: 2) { item in
                        EmptyView()
                            .frame(width: 100, height: 32)
                            .accessibilityIdentifier("row-\(item)")
                    }
                }
                .frame(width: 120, height: 160)
                .accessibilityIdentifier("scroll")
            }
        }

        let tester = ViewTester {
            LargeList()
        }
        .setSize(Size(width: 120, height: 160))
        .performLayout()

        #expect(tester.findNodeByAccessibilityIdentifier("row-0") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("row-200") == nil)

        let scrollNode = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scrollNode.scrollToViewNodeIfFoundIt(200, anchor: .top)

        #expect(tester.findNodeByAccessibilityIdentifier("row-200") != nil)
    }

    @Test
    func lazyVStackMeasuredHeightsUpdateContentHeight() {
        struct VariableHeightList: View {
            let items = Array(0..<3)

            var body: some View {
                ScrollView(.vertical) {
                    LazyVStack(items, id: \.self, spacing: 5, estimatedRowHeight: 20, overscan: 2) { item in
                        EmptyView()
                            .frame(width: 100, height: item == 1 ? 80 : 20)
                            .accessibilityIdentifier("row-\(item)")
                    }
                }
                .frame(width: 120, height: 80)
                .accessibilityIdentifier("scroll")
            }
        }

        let tester = ViewTester {
            VariableHeightList()
        }
        .setSize(Size(width: 120, height: 80))
        .performLayout()
        .performLayout()

        let row2 = tester.findNodeById(2)

        #expect(row2?.frame.origin.y == 110)
    }

    @Test
    func lazyVStackRepositionsFollowingRowsWhenVisibleRowGrowsUnderSameID() {
        let state = LazyVStackDynamicHeightState()
        state.expandedItem = nil
        state.expandedHeight = 40

        let tester = ViewTester {
            DynamicLazyVStackHeightList(state: state, spacing: 5, viewportHeight: 220)
        }
        .setSize(Size(width: 120, height: 220))
        .performLayout()
        .performLayout()

        #expect(tester.findNodeById(2)?.frame.origin.y == 90)

        state.expandedItem = 1
        state.expandedHeight = 120
        tester.invalidateContent().performLayout()

        #expect(tester.findNodeById(2)?.frame.origin.y == 170)
    }

    @Test
    func scrollToOffscreenLazyRowUsesEstimatedFrameAndBottomAnchor() throws {
        struct LargeList: View {
            let items = Array(0..<500)

            var body: some View {
                ScrollView(.vertical) {
                    LazyVStack(items, id: \.self, spacing: 0, estimatedRowHeight: 40, overscan: 2) { item in
                        EmptyView()
                            .frame(width: 100, height: 40)
                            .accessibilityIdentifier("row-\(item)")
                    }
                }
                .frame(width: 120, height: 160)
                .accessibilityIdentifier("scroll")
            }
        }

        let tester = ViewTester {
            LargeList()
        }
        .setSize(Size(width: 120, height: 160))
        .performLayout()

        let scrollNode = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scrollNode.scrollToViewNodeIfFoundIt(300, anchor: .bottom)

        #expect(scrollNode.contentOffset.y == 11_880)
        #expect(tester.findNodeByAccessibilityIdentifier("row-300") != nil)
    }

    @Test
    func scrollToVisibleLazyRowBottomUsesUpdatedHeightAfterSameIDGrowth() throws {
        let state = LazyVStackDynamicHeightState()
        state.expandedItem = nil
        state.expandedHeight = 40

        let tester = ViewTester {
            DynamicLazyVStackHeightList(state: state, spacing: 0, viewportHeight: 100)
        }
        .setSize(Size(width: 120, height: 100))
        .performLayout()
        .performLayout()

        var scrollNode = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scrollNode.scrollToViewNodeIfFoundIt(2, anchor: .bottom)
        #expect(scrollNode.contentOffset.y == 20)

        state.expandedItem = 2
        state.expandedHeight = 180
        tester.invalidateContent()

        scrollNode = try #require(firstScrollView(in: tester.containerView.viewTree.rootNode))
        scrollNode.scrollToViewNodeIfFoundIt(2, anchor: .bottom)

        #expect(scrollNode.contentOffset.y == 160)
    }

    @Test
    func lazyVStackChatLikeMarkdownRowKeepsMeasuredHeight() {
        let longMessage = """
        Что сделал:
        - Проанализировал текущий сайт: Swift Package + Ignite generator.
        - `Content/blog/*.md` с frontmatter.
        - `Assets/` со статикой: styles/images/fonts/js/CNAME.
        - Принял архитектурное решение: **Vite + TypeScript как build-платформа**.
        - Static SSG без SPA runtime: генерация реальных HTML-файлов для GitHub Pages.
        """

        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack([0, 1], id: \.self, alignment: .leading, spacing: 24, estimatedRowHeight: 80, overscan: 2) { item in
                    if item == 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("SLOPPY")
                                .font(.system(size: 13))

                            Color.clear
                                .frame(height: 1)

                            Text(markdown: longMessage)
                                .font(.system(size: 17))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("assistant-message-text")
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("assistant-row")
                    } else {
                        Color.red
                            .frame(width: 100, height: 24)
                            .accessibilityIdentifier("next-row")
                    }
                }
            }
            .frame(width: 360, height: 180)
        }
        .setSize(Size(width: 360, height: 180))
        .performLayout()
        .performLayout()

        let assistantRow = tester.findNodeByAccessibilityIdentifier("assistant-row")
        let textNode = tester.findNodeByAccessibilityIdentifier("assistant-message-text")
        let nextRow = tester.findNodeByAccessibilityIdentifier("next-row")
        let assistantMaxY = assistantRow?.absoluteFrame().maxY ?? 0
        let nextMinY = nextRow?.absoluteFrame().minY ?? 0

        #expect((assistantRow?.frame.height ?? 0) > 150)
        #expect((textNode?.frame.height ?? 0) > 110)
        #expect(nextMinY >= assistantMaxY + 24)
    }

    @Test
    func lazyVStackPropagatesEnvironmentToVisibleRowsOnce() throws {
        let counter = LazyVStackEnvironmentUpdateCounter()

        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack(Array(0..<100), id: \.self, estimatedRowHeight: 24, overscan: 2) { item in
                    LazyVStackEnvironmentCountingRow(id: item, counter: counter)
                }
            }
            .frame(width: 120, height: 120)
        }
        .setSize(Size(width: 120, height: 120))
        .performLayout()

        let lazyNode = try #require(firstLazyVStackNode(in: tester.containerView.viewTree.rootNode))
        let visibleRows = lazyVStackEnvironmentCountingRows(in: lazyNode)
        #expect(!visibleRows.isEmpty)

        counter.reset()
        var environment = lazyNode.environment
        environment.lazyVStackEnvironmentCounter = 1
        lazyNode.updateEnvironment(environment)

        for row in visibleRows {
            #expect(counter.updateCounts[row.rowID] == 1)
        }

        counter.reset()
        lazyNode.updateEnvironment(lazyNode.environment)
        #expect(counter.updateCounts.isEmpty)
    }

    @Test
    func scrollingDoesNotResendLayoutPropertiesToRowsThatStayMounted() throws {
        let counter = LazyVStackEnvironmentUpdateCounter()
        let tester = ViewTester {
            ScrollView(.vertical) {
                LazyVStack(Array(0..<100), id: \.self, spacing: 0, rowHeight: { _ in 24 }, overscan: 0) { item in
                    LazyVStackEnvironmentCountingRow(id: item, counter: counter)
                }
            }
        }.setSize(Size(width: 120, height: 120)).performLayout()

        let root = tester.containerView.viewTree.rootNode
        let scroll = try #require(firstScrollView(in: root))
        let retainedRow = try #require(root.findNodeById(AnyHashable(4)))
        counter.reset()
        scroll.scrollToViewNodeIfFoundIt(2, anchor: .top)

        #expect(root.findNodeById(AnyHashable(4)) === retainedRow)
        #expect(root.findNodeById(AnyHashable(7)) != nil)
        #expect(counter.layoutUpdateCounts[4] == nil)
    }
}

@MainActor
private func firstScrollView(in node: ViewNode) -> ScrollViewNode? {
    if let scrollView = node as? ScrollViewNode {
        return scrollView
    }

    if let root = node as? ViewRootNode {
        return firstScrollView(in: root.contentNode)
    }

    if let modifier = node as? ViewModifierNode {
        return firstScrollView(in: modifier.contentNode)
    }

    if let container = node as? ViewContainerNode {
        for child in container.nodes {
            if let scrollView = firstScrollView(in: child) {
                return scrollView
            }
        }
    }

    return nil
}

@MainActor
private final class LazyVStackEnvironmentUpdateCounter {
    var updateCounts: [Int: Int] = [:]
    var layoutUpdateCounts: [Int: Int] = [:]

    func record(rowID: Int) {
        updateCounts[rowID, default: 0] += 1
    }

    func reset() {
        updateCounts.removeAll()
        layoutUpdateCounts.removeAll()
    }
}

@MainActor
private final class LazyVStackDynamicHeightState {
    var expandedItem: Int?
    var expandedHeight: Float = 40
}

private struct DynamicLazyVStackHeightList: View {
    let state: LazyVStackDynamicHeightState
    let spacing: Float
    let viewportHeight: Float

    private let items = Array(0..<3)

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(items, id: \.self, alignment: .leading, spacing: spacing, estimatedRowHeight: 40, overscan: 3) { item in
                EmptyView()
                    .frame(width: 100, height: rowHeight(for: item))
                    .accessibilityIdentifier("row-\(item)")
            }
        }
        .frame(width: 120, height: viewportHeight)
        .accessibilityIdentifier("scroll")
    }

    private func rowHeight(for item: Int) -> Float {
        state.expandedItem == item ? state.expandedHeight : 40
    }
}

private final class LazyVStackMeasurementRecorder {
    var proposals: [ProposedViewSize] = []
}

private struct LazyVStackMeasuredRow: View, ViewNodeBuilder {
    let measurements: LazyVStackMeasurementRecorder
    var body: Never { fatalError("This fixture builds its node directly") }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = LazyVStackMeasuredRowNode(content: self)
        node.updateEnvironment(context.environment)
        return node
    }
}

private final class LazyVStackMeasuredRowNode: ViewNode {
    let measurements: LazyVStackMeasurementRecorder

    init(content: LazyVStackMeasuredRow) {
        self.measurements = content.measurements
        super.init(content: content)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        measurements.proposals.append(proposal)
        return proposal.replacingUnspecifiedDimensions(by: Size(width: 120, height: 24))
    }
}

private struct LazyVStackEnvironmentCountingRow: View, ViewNodeBuilder {
    typealias Body = Never

    let id: Int
    let counter: LazyVStackEnvironmentUpdateCounter

    var body: Never { fatalError("This fixture builds its node directly") }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = LazyVStackEnvironmentCountingRowNode(
            content: self,
            rowID: id,
            counter: counter
        )
        node.updateEnvironment(context.environment)
        return node
    }
}

private final class LazyVStackEnvironmentCountingRowNode: ViewNode {
    let rowID: Int
    let counter: LazyVStackEnvironmentUpdateCounter

    init<Content: View>(
        content: Content,
        rowID: Int,
        counter: LazyVStackEnvironmentUpdateCounter
    ) {
        self.rowID = rowID
        self.counter = counter
        super.init(content: content)
    }

    override func updateEnvironment(_ parentEnvironment: EnvironmentValues) {
        let previousVersion = environment.version
        super.updateEnvironment(parentEnvironment)
        if environment.version != previousVersion {
            counter.record(rowID: rowID)
        }
    }

    override func updateLayoutProperties(_ props: LayoutProperties) {
        counter.layoutUpdateCounts[rowID, default: 0] += 1
        super.updateLayoutProperties(props)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        Size(width: proposal.width ?? 100, height: 24)
    }
}

@MainActor
private func firstLazyVStackNode(in node: ViewNode) -> ViewNode? {
    if String(describing: type(of: node)).hasPrefix("LazyVStackNode") {
        return node
    }

    if let root = node as? ViewRootNode {
        return firstLazyVStackNode(in: root.contentNode)
    }

    if let modifier = node as? ViewModifierNode {
        return firstLazyVStackNode(in: modifier.contentNode)
    }

    if let container = node as? ViewContainerNode {
        for child in container.nodes {
            if let lazyNode = firstLazyVStackNode(in: child) {
                return lazyNode
            }
        }
    }

    return nil
}

@MainActor
private func lazyVStackEnvironmentCountingRows(in node: ViewNode) -> [LazyVStackEnvironmentCountingRowNode] {
    var result: [LazyVStackEnvironmentCountingRowNode] = []

    if let row = node as? LazyVStackEnvironmentCountingRowNode {
        result.append(row)
    }

    if let root = node as? ViewRootNode {
        result += lazyVStackEnvironmentCountingRows(in: root.contentNode)
    } else if let modifier = node as? ViewModifierNode {
        result += lazyVStackEnvironmentCountingRows(in: modifier.contentNode)
    } else if let container = node as? ViewContainerNode {
        for child in container.nodes {
            result += lazyVStackEnvironmentCountingRows(in: child)
        }
    }

    return result
}
