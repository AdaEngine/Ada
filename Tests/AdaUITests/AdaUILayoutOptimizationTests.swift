//
//  AdaUILayoutOptimizationTests.swift
//  AdaEngine
//

@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Observation
import Synchronization
import Testing

@MainActor
struct AdaUILayoutOptimizationTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func scrollViewProxyRegistryDoesNotTriggerObservationInvalidation() {
        let proxy = _ScrollViewProxy()
        let didInvalidate = Mutex(false)

        withObservationTracking {
            _ = proxy.subscribedScrollViewNodes.count
        } onChange: {
            didInvalidate.withLock { value in
                value = true
            }
        }

        proxy.subscribedScrollViewNodes = []

        #expect(!didInvalidate.withLock { $0 })
    }

    @Test
    func repeatedContainerLayoutWithSameSizeSkipsCleanSubtreeLayout() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            CountingFixedView(counter: counter, size: Size(width: 120, height: 80))
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        counter.layoutPasses = 0
        UILayoutDebugCounters.isEnabled = true
        UILayoutDebugCounters.reset()
        tester.performLayout()
        let snapshot = UILayoutDebugCounters.snapshot
        UILayoutDebugCounters.isEnabled = false

        #expect(counter.layoutPasses == 0)
        #expect(snapshot.layoutPasses == 0)
    }

    @Test
    func geometryReaderDoesNotRebuildContentWhenGeometryIsUnchanged() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            GeometryReader { proxy in
                CountingFixedView(counter: counter, size: counter.recordGeometryBuild(size: proxy.size))
            }
        }
        .setSize(Size(width: 320, height: 180))
        .performLayout()

        let buildsAfterInitialLayout = counter.geometryBuilds
        tester.performLayout()

        #expect(counter.geometryBuilds == buildsAfterInitialLayout)
    }

    /// Editor workbenches sit inside geometry readers. An animated state change deep inside swaps the
    /// animation controller into their environment; that must not rebuild the whole reader body.
    @Test
    func geometryReaderDoesNotRebuildContentForAnimatedDescendantStateChange() {
        let counter = LayoutOptimizationCounter()
        let leafCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    CountingFixedView(counter: counter, size: counter.recordGeometryBuild(size: Size(width: proxy.size.width, height: 40)))
                    StableSizeStateLeaf(recorder: recorder, counter: leafCounter)
                }
            }
        }
        .setSize(Size(width: 320, height: 180))
        .performLayout()

        let buildsAfterInitialLayout = counter.geometryBuilds
        withAnimation(Animation.linear(duration: 1)) {
            recorder.binding?.wrappedValue += 1
        }
        tester.containerView.layoutIfNeeded()
        tester.advanceFrame(deltaTime: 0.25)
        tester.containerView.layoutIfNeeded()
        tester.advanceFrame(deltaTime: 1)
        tester.containerView.layoutIfNeeded()

        #expect(recorder.renderedValues.last == 1)
        #expect(counter.geometryBuilds == buildsAfterInitialLayout)
    }

    @Test
    func geometryReaderUsesParentProposalForOwnSize() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            GeometryReader { proxy in
                CountingFixedView(
                    counter: counter,
                    size: counter.recordGeometryBuild(size: proxy.size)
                )
                .frame(width: 960, height: 600)
            }
        }
        .setSize(Size(width: 320, height: 180))
        .performLayout()

        let rootContent = tester.containerView.viewTree.rootNode.contentNode

        #expect(rootContent.frame.size == Size(width: 320, height: 180))
        #expect(counter.geometryBuilds >= 1)
    }

    @Test
    func geometryReaderRebuildsContentWhenGeometryChanges() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            GeometryReader { proxy in
                CountingFixedView(counter: counter, size: counter.recordGeometryBuild(size: proxy.size))
            }
        }
        .setSize(Size(width: 320, height: 180))
        .performLayout()

        let buildsAfterInitialLayout = counter.geometryBuilds
        tester
            .setSize(Size(width: 360, height: 180))
            .performLayout()

        #expect(counter.geometryBuilds > buildsAfterInitialLayout)
    }

    @Test
    func geometryReaderRebuildsContentWhenObservedStateChanges() async {
        let model = GeometryReaderObservableModel()
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            GeometryReader { _ in
                if model.showsPopup {
                    CountingFixedView(counter: counter, size: Size(width: 120, height: 30))
                        .accessibilityIdentifier("geometry-popup")
                }
            }
        }
        .setSize(Size(width: 320, height: 180))
        .performLayout()

        #expect(tester.findNodeByAccessibilityIdentifier("geometry-popup") == nil)

        model.showsPopup = true
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        #expect(tester.findNodeByAccessibilityIdentifier("geometry-popup") != nil)
    }

    @Test
    func geometryReaderReportsOwnFrameInCoordinateSpaces() {
        let recorder = GeometryFrameRecorder()
        let namedSpace = NamedViewCoordinateSpace.named("geometry-container")

        _ = ViewTester {
            ZStack(anchor: .topLeading) {
                GeometryReader { proxy in
                    GeometryFrameProbe(
                        recorder: recorder,
                        localFrame: proxy.frame(in: .local),
                        globalFrame: proxy.frame(in: .global),
                        namedFrame: proxy.frame(in: namedSpace),
                        size: proxy.size
                    )
                }
                .frame(width: 80, height: 40)
                .offset(x: 25, y: 15)
            }
            .frame(width: 200, height: 100, alignment: .topLeading)
            .coordinateSpace(namedSpace)
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        #expect(recorder.size == Size(width: 80, height: 40))
        #expect(recorder.localFrame == Rect(x: 0, y: 0, width: 80, height: 40))
        #expect(recorder.namedFrame == Rect(x: 25, y: 15, width: 80, height: 40))
        #expect(recorder.globalFrame == Rect(x: 75, y: 65, width: 80, height: 40))
    }

    @Test
    func stateChangeStillUpdatesLayoutOnNextLayoutPass() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            StatefulLayoutOptimizationView(counter: counter)
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        let initialFrame = tester.findNodeByAccessibilityIdentifier("state-child")?.frame
        let toggleFrame = tester.findNodeByAccessibilityIdentifier("toggle")?.absoluteFrame() ?? .zero
        let toggleCenter = Point(toggleFrame.midX, toggleFrame.midY)
        tester.sendMouseEvent(at: toggleCenter, button: .left, phase: .began)
        tester.sendMouseEvent(at: toggleCenter, button: .left, phase: .ended)
        tester.performLayout()

        let updatedFrame = tester.findNodeByAccessibilityIdentifier("state-child")?.frame
        #expect(initialFrame?.height == 30)
        #expect(updatedFrame?.height == 80)
    }

    @Test
    func stackLayoutReusesMeasurementsInsidePlacementPass() {
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            VStack(spacing: 4) {
                CountingFixedView(counter: counter, size: Size(width: 40, height: 10))
                CountingFixedView(counter: counter, size: Size(width: 50, height: 20))
                CountingFixedView(counter: counter, size: Size(width: 60, height: 30))
            }
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        counter.sizeThatFitsCalls = 0
        tester
            .setSize(Size(width: 320, height: 200))
            .performLayout()

        #expect(counter.sizeThatFitsCalls <= 12)
    }

    @Test
    func leafStateChangeWithStableSizeDoesNotRelayoutLargeScreen() {
        let staticCounter = LayoutOptimizationCounter()
        let leafCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            VStack(spacing: 0) {
                CountingFixedView(counter: staticCounter, size: Size(width: 280, height: 120))
                    .accessibilityIdentifier("large-static-panel")
                StableSizeStateLeaf(recorder: recorder, counter: leafCounter)
            }
            .frame(width: 320, height: 240)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        staticCounter.layoutPasses = 0
        leafCounter.layoutPasses = 0
        UILayoutDebugCounters.isEnabled = true
        UILayoutDebugCounters.reset()

        recorder.binding?.wrappedValue += 1
        tester.performLayout()

        let snapshot = UILayoutDebugCounters.snapshot
        UILayoutDebugCounters.isEnabled = false

        #expect(recorder.renderedValues.last == 1)
        #expect(staticCounter.layoutPasses == 0)
        #expect(leafCounter.layoutPasses >= 1)
        #expect(snapshot.rebuilds == 1)
    }

    /// A transient animation swaps the animation controller into the whole tree's environment.
    /// That swap must not mark every node dirty, or each animated frame (and the next unrelated
    /// layout) re-lays out the entire window.
    @Test
    func animatedLeafStateChangeDoesNotRelayoutLargeScreen() {
        let staticCounter = LayoutOptimizationCounter()
        let leafCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            VStack(spacing: 0) {
                CountingFixedView(counter: staticCounter, size: Size(width: 280, height: 120))
                    .accessibilityIdentifier("large-static-panel")
                StableSizeStateLeaf(recorder: recorder, counter: leafCounter)
            }
            .frame(width: 320, height: 240)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        staticCounter.layoutPasses = 0
        withAnimation(Animation.linear(duration: 1)) {
            recorder.binding?.wrappedValue += 1
        }
        tester.containerView.layoutIfNeeded()
        tester.advanceFrame(deltaTime: 0.25)
        tester.containerView.layoutIfNeeded()
        tester.advanceFrame(deltaTime: 1)
        tester.containerView.layoutIfNeeded()

        // An unrelated relayout after the animation must find the static panel clean.
        tester.containerView.setNeedsLayout()
        tester.containerView.layoutIfNeeded()

        #expect(recorder.renderedValues.last == 1)
        #expect(staticCounter.layoutPasses == 0)
    }

    /// Rows rebuilt under an animated state change receive the animation controller in their environment.
    /// That alone must not add layout work: the animated rebuild lays rows out exactly as often as
    /// the same rebuild without animation.
    @Test
    func animatedParentRebuildLaysOutRowsLikeUnanimatedRebuild() {
        func rowLayoutPasses(animated: Bool) -> (layoutPasses: Int, updatePasses: Int) {
            let rowCounter = LayoutOptimizationCounter()
            let recorder = LeafStateRecorder()
            let tester = ViewTester {
                AnimatedSelectionList(recorder: recorder, rowCounter: rowCounter)
            }
            .setSize(Size(width: 320, height: 240))
            .performLayout()

            rowCounter.layoutPasses = 0
            rowCounter.updatePasses = 0
            withAnimation(animated ? Animation.linear(duration: 1) : nil) {
                recorder.binding?.wrappedValue = 1
            }
            tester.containerView.layoutIfNeeded()
            tester.advanceFrame(deltaTime: 0.25)
            tester.containerView.layoutIfNeeded()
            // An unrelated relayout afterwards finds the rows clean.
            tester.containerView.setNeedsLayout()
            tester.containerView.layoutIfNeeded()
            #expect(recorder.renderedValues.last == 1)
            return (rowCounter.layoutPasses, rowCounter.updatePasses)
        }

        let unanimated = rowLayoutPasses(animated: false)
        let animated = rowLayoutPasses(animated: true)

        #expect(animated.updatePasses == 4)
        #expect(animated.layoutPasses == unanimated.layoutPasses)
    }

    /// A parent re-render that rebuilds rows with identical values must keep their layout and cached measurements,
    /// so a selection change in a large list costs only the rows that actually changed.
    @Test
    func parentRebuildWithUnchangedRowsSkipsRowLayoutAndMeasurement() {
        let rowCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            StableRowsSelectionList(recorder: recorder, rowCounter: rowCounter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        rowCounter.layoutPasses = 0
        rowCounter.sizeThatFitsCalls = 0
        rowCounter.updatePasses = 0
        recorder.binding?.wrappedValue = 1
        tester.containerView.layoutIfNeeded()

        #expect(recorder.renderedValues.last == 1)
        #expect(rowCounter.updatePasses == 6)
        #expect(rowCounter.layoutPasses == 0)
        #expect(rowCounter.sizeThatFitsCalls == 0)
        let marker = tester.findNodeByAccessibilityIdentifier("stable-rows-marker")
        #expect(marker?.frame.size == Size(width: 60, height: 20))
    }

    /// Rows wrapped in custom views, backgrounds and overlays are rebuilt through nested erased layouts;
    /// unchanged rows must still keep their layout and cached measurements.
    @Test
    func parentRebuildWithUnchangedDecoratedRowsSkipsRowMeasurement() {
        let rowCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            StableDecoratedRowsList(recorder: recorder, rowCounter: rowCounter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        rowCounter.layoutPasses = 0
        rowCounter.sizeThatFitsCalls = 0
        rowCounter.updatePasses = 0
        recorder.binding?.wrappedValue = 1
        tester.containerView.layoutIfNeeded()

        #expect(recorder.renderedValues.last == 1)
        #expect(rowCounter.updatePasses == 18)
        #expect(rowCounter.layoutPasses == 0)
        #expect(rowCounter.sizeThatFitsCalls == 0)
    }

    /// An unanimated parent update must not walk a geometry reader's subtree to swap in and restore an
    /// animation controller that is already the one in its environment.
    @Test
    func unanimatedGeometryReaderUpdateSkipsTransientEnvironmentWalk() {
        let counter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            GeometryReaderStateHost(recorder: recorder, counter: counter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        counter.environmentApplications = 0
        recorder.binding?.wrappedValue = 1
        tester.containerView.layoutIfNeeded()

        #expect(recorder.renderedValues.last == 1)
        #expect(counter.environmentApplications == 1)
    }

    /// A section whose escaping content closure reads the same observable value as its parent body must be
    /// built once per change: the parent rebuild already evaluates it with the new value.
    @Test
    func observedChangeReadByParentAndNestedSectionBuildsSectionOnce() async {
        let model = InspectorLikeModel()
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            InspectorLikeView(model: model, counter: counter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        counter.geometryBuilds = 0
        model.selection = "b"
        for _ in 0..<4 {
            await Task.yield()
        }
        tester.performLayout()

        #expect(model.lastRenderedSelection == "b")
        #expect(counter.geometryBuilds == 1)
    }

    /// A value read only inside a nested section's content must still update that section.
    @Test
    func observedChangeReadOnlyByNestedSectionUpdatesIt() async {
        let model = InspectorLikeModel()
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            InspectorLikeView(model: model, counter: counter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        for value in 1...3 {
            model.detail = value
            for _ in 0..<4 {
                await Task.yield()
            }
            tester.performLayout()
            #expect(model.lastRenderedDetail == value)
        }
        model.selection = "b"
        for _ in 0..<4 {
            await Task.yield()
        }
        model.detail = 10
        for _ in 0..<4 {
            await Task.yield()
        }
        tester.performLayout()
        #expect(model.lastRenderedDetail == 10)
    }

    /// Skipping unchanged rows must still relayout a row whose leaf changed size, and move the rows after it.
    @Test
    func parentRebuildRelaysOutRowWhoseLeafChangedSize() throws {
        let rowCounter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            StableRowsSelectionList(recorder: recorder, rowCounter: rowCounter)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        recorder.binding?.wrappedValue = 2
        tester.containerView.layoutIfNeeded()

        let grownLeaf = try #require(tester.findNodeByAccessibilityIdentifier("stable-row-leaf-2"))
        let nextRow = try #require(tester.findNodeByAccessibilityIdentifier("stable-row-3"))
        let grownRow = try #require(tester.findNodeByAccessibilityIdentifier("stable-row-2"))
        #expect(grownLeaf.frame.size == Size(width: 120, height: 50))
        #expect(nextRow.absoluteFrame().minY == grownRow.absoluteFrame().maxY)
    }

    /// Text whose string changes inside otherwise unchanged wrappers must still be measured again.
    @Test
    func parentRebuildRelaysOutTextWhoseStringChanged() throws {
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            StableRowsTextLabel(recorder: recorder)
        }
        .setSize(Size(width: 400, height: 100))
        .performLayout()

        let initialWidth = try #require(tester.findNodeByAccessibilityIdentifier("stable-rows-label")).frame.width
        recorder.binding?.wrappedValue = 1
        tester.containerView.layoutIfNeeded()
        let updatedWidth = try #require(tester.findNodeByAccessibilityIdentifier("stable-rows-label")).frame.width

        #expect(updatedWidth > initialWidth)
    }

    @Test
    func stableSizeStateChangeSchedulesLayoutIfNeededForRebuiltSubtree() {
        let counter = LayoutOptimizationCounter()
        let recorder = LeafStateRecorder()
        let tester = ViewTester {
            StableSizeSwappingStateLeaf(recorder: recorder, counter: counter)
                .frame(width: 120, height: 60)
        }
        .setSize(Size(width: 160, height: 100))
        .performLayout()

        recorder.binding?.wrappedValue = 1
        tester.containerView.layoutIfNeeded()

        let updatedNode = tester.findNodeByAccessibilityIdentifier("stable-swap-b")
        #expect(updatedNode?.frame.size == Size(width: 80, height: 30))
    }

    @Test
    func observableLeafChangeWithStableSizeDoesNotRelayoutLargeScreen() async {
        let counter = LayoutOptimizationCounter()
        let model = StableSizeObservableModel()
        let recorder = StableSizeObservableRecorder()
        let tester = ViewTester {
            VStack(spacing: 0) {
                CountingFixedView(counter: counter, size: Size(width: 280, height: 120))
                    .accessibilityIdentifier("large-static-panel")
                StableSizeObservableLeaf(model: model, recorder: recorder, counter: counter)
            }
            .frame(width: 320, height: 240)
        }
        .setSize(Size(width: 320, height: 240))
        .performLayout()

        model.value = 1
        for _ in 0..<3 {
            await Task.yield()
        }

        counter.layoutPasses = 0
        tester.performLayout()

        #expect(recorder.renderedValues.last == 1)
        #expect(counter.layoutPasses == 0)
    }

    @Test
    func nestedObservableChangeDoesNotInvalidateParentSiblings() async throws {
        let model = NestedObservablePanelModel()
        let topCounter = LayoutOptimizationCounter()
        let workspaceCounter = LayoutOptimizationCounter()
        let window = UIWindow(frame: Rect(x: 0, y: 0, width: 320, height: 240))
        let containerView = UIContainerView(
            rootView: NestedObservableInvalidationRoot(
                model: model,
                topCounter: topCounter,
                workspaceCounter: workspaceCounter
            )
        )

        containerView.frame = Rect(x: 0, y: 0, width: 320, height: 240)
        window.addSubview(containerView)
        window.layoutIfNeeded()
        _ = window.consumeDirtyRect()

        topCounter.updatePasses = 0
        workspaceCounter.updatePasses = 0

        model.showPanel = false
        for _ in 0..<3 {
            await Task.yield()
        }

        let dirtyRect = try #require(window.consumeDirtyRect())
        containerView.layoutIfNeeded()

        #expect(topCounter.updatePasses == 0)
        #expect(workspaceCounter.updatePasses > 0)
        #expect(dirtyRect == Rect(x: 0, y: 40, width: 320, height: 200))
        #expect(containerView.viewTree.rootNode.findNodyByAccessibilityIdentifier("left-panel") == nil)
        #expect(containerView.viewTree.rootNode.findNodyByAccessibilityIdentifier("main-panel")?.frame.size == Size(width: 320, height: 200))
    }

    @Test
    func observedLayoutPriorityChangeRelayoutsParentStack() async throws {
        let model = ObservableLayoutPriorityModel()
        let tester = ViewTester {
            ObservableLayoutPriorityView(model: model)
        }
        .setSize(Size(width: 300, height: 80))
        .performLayout()

        let initialPrimaryWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("priority-primary")?.frame.width
        )
        let initialSecondaryWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("priority-secondary")?.frame.width
        )

        model.primaryIsHighPriority = false
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        let updatedPrimaryWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("priority-primary")?.frame.width
        )
        let updatedSecondaryWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("priority-secondary")?.frame.width
        )

        #expect(initialPrimaryWidth > initialSecondaryWidth)
        #expect(updatedPrimaryWidth < updatedSecondaryWidth)
    }

    @Test
    func observedKeyedReorderRelayoutsEqualSizeStack() async throws {
        let model = ObservableKeyedOrderModel()
        let tester = ViewTester {
            ObservableKeyedOrderView(model: model)
        }
        .setSize(Size(width: 200, height: 40))
        .performLayout()

        let initialFirstX = try #require(
            tester.findNodeByAccessibilityIdentifier("ordered-1")?.absoluteFrame().minX
        )
        let initialSecondX = try #require(
            tester.findNodeByAccessibilityIdentifier("ordered-2")?.absoluteFrame().minX
        )

        model.items.reverse()
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        let updatedFirstX = try #require(
            tester.findNodeByAccessibilityIdentifier("ordered-1")?.absoluteFrame().minX
        )
        let updatedSecondX = try #require(
            tester.findNodeByAccessibilityIdentifier("ordered-2")?.absoluteFrame().minX
        )

        #expect(initialFirstX < initialSecondX)
        #expect(updatedFirstX > updatedSecondX)
    }

    @Test
    func observedFrameRuleChangeRelayoutsInsideFixedContainer() async throws {
        let model = ObservableFrameRuleModel()
        let tester = ViewTester {
            ObservableFrameRuleView(model: model)
        }
        .setSize(Size(width: 300, height: 40))
        .performLayout()

        let initialWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("dynamic-frame")?.frame.width
        )

        model.isExpanded = true
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        let updatedWidth = try #require(
            tester.findNodeByAccessibilityIdentifier("dynamic-frame")?.frame.width
        )

        #expect(initialWidth == 80)
        #expect(updatedWidth == 120)
    }

    @Test
    func observedFrameAlignmentChangeRelayoutsUnchangedModifierFrame() async throws {
        let model = ObservableFrameAlignmentModel()
        let tester = ViewTester {
            ObservableFrameAlignmentView(model: model)
        }
        .setSize(Size(width: 200, height: 40))
        .performLayout()

        let initialX = try #require(
            tester.findNodeByAccessibilityIdentifier("alignment-child")?.absoluteFrame().minX
        )

        model.isTrailing = true
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        let updatedX = try #require(
            tester.findNodeByAccessibilityIdentifier("alignment-child")?.absoluteFrame().minX
        )

        #expect(initialX == 0)
        #expect(updatedX == 160)
    }

    @Test
    func parentRebuildPassesAnUnchangedEnvironmentToReusedChildren() async throws {
        let model = ParentRebuildModel()
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            ParentRebuildRoot(model: model, counter: counter)
        }
        .setSize(Size(width: 320, height: 400))
        .performLayout()

        let cell = try #require(tester.findNodeByAccessibilityIdentifier("parent-rebuild-row-2-5"))
        var leaf: ViewNode = cell
        while let modifier = leaf as? ViewModifierNode {
            leaf = modifier.contentNode
        }
        let environment = leaf.environment
        // Rebuilds the root body; every cell receives equal content and an equal environment.
        model.title = "Updated"
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        #expect(tester.findNodeByAccessibilityIdentifier("parent-rebuild-title-Updated") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("parent-rebuild-row-2-5") === cell)
        // A changed snapshot would mark the node for layout and rebuild its environment readers.
        #expect(leaf.environment.hasEquivalentValues(as: environment))
        #expect(leaf.environment.version == environment.version)
    }

    @Test
    func parentRebuildStillRelayoutsNestedContainerWhoseChildChangedSize() async throws {
        let model = ParentRebuildModel()
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            ParentRebuildRoot(model: model, counter: counter)
        }
        .setSize(Size(width: 320, height: 400))
        .performLayout()

        model.rowHeight = 20
        for _ in 0..<3 {
            await Task.yield()
        }
        tester.performLayout()

        let title = try #require(tester.findNodeByAccessibilityIdentifier("parent-rebuild-title-Initial"))
        let last = try #require(tester.findNodeByAccessibilityIdentifier("parent-rebuild-row-3-11"))
        #expect(last.frame.size == Size(width: 20, height: 20))
        #expect(last.absoluteFrame().minY == title.absoluteFrame().maxY + 3 * 20)
    }

    @Test
    func typingIntoTextFieldWithoutParentRebuildResizesEnclosingStack() throws {
        final class Model {
            var text = "ab"
        }

        let model = Model()
        let tester = ViewTester {
            HStack(spacing: 0) {
                CountingFixedView(counter: LayoutOptimizationCounter(), size: Size(width: 10, height: 20))
                    .accessibilityIdentifier("text-field-leading")
                TextField(
                    "",
                    text: Binding(
                        get: { model.text },
                        set: { model.text = $0 }
                    )
                )
                .fixedSize()
                CountingFixedView(counter: LayoutOptimizationCounter(), size: Size(width: 10, height: 20))
                    .accessibilityIdentifier("text-field-trailing")
            }
        }
        .setSize(Size(width: 600, height: 100))
        .performLayout()

        func fieldWidth() throws -> Float {
            let leading = try #require(tester.findNodeByAccessibilityIdentifier("text-field-leading"))
            let trailing = try #require(tester.findNodeByAccessibilityIdentifier("text-field-trailing"))
            return trailing.absoluteFrame().minX - leading.absoluteFrame().maxX
        }

        let initialWidth = try fieldWidth()
        let leading = try #require(tester.findNodeByAccessibilityIdentifier("text-field-leading"))
        let focusPoint = Point(leading.absoluteFrame().maxX + initialWidth / 2, leading.absoluteFrame().midY)
        tester.sendMouseEvent(at: focusPoint, phase: .began, time: 0)
        tester.sendMouseEvent(at: focusPoint, phase: .ended, time: 0.01)
        tester.sendTextInput(String(repeating: "x", count: 30), time: 0.02)
        tester.performLayout()

        #expect(model.text.count > 30)
        #expect(try fieldWidth() > initialWidth)
    }

    @Test
    func parentOrientationChangeStillReachesRetainedSpacerInsideBackground() async throws {
        let model = ErasedLayoutModel()
        let tester = ViewTester {
            ErasedLayoutRoot(model: model, counter: LayoutOptimizationCounter())
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        let trailing = try #require(tester.findNodeByAccessibilityIdentifier("erased-trailing"))
        #expect(trailing.absoluteFrame().maxX == 300)

        model.vertical = true
        for _ in 0..<4 {
            await Task.yield()
        }
        tester.performLayout()

        let movedTrailing = try #require(tester.findNodeByAccessibilityIdentifier("erased-trailing"))
        #expect(movedTrailing.absoluteFrame().maxY == 200)
        #expect(movedTrailing.absoluteFrame().maxX < 300)
    }

    @Test
    func erasedStackSpacingChangeRelayoutsChildren() async throws {
        let model = ErasedLayoutModel()
        let tester = ViewTester {
            ErasedLayoutRoot(model: model, counter: LayoutOptimizationCounter())
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        let leading = try #require(tester.findNodeByAccessibilityIdentifier("erased-leading"))
        let middle = try #require(tester.findNodeByAccessibilityIdentifier("erased-middle"))
        #expect(middle.absoluteFrame().minX == leading.absoluteFrame().maxX)

        model.spacing = 7
        for _ in 0..<4 {
            await Task.yield()
        }
        tester.performLayout()

        let updatedLeading = try #require(tester.findNodeByAccessibilityIdentifier("erased-leading"))
        let updatedMiddle = try #require(tester.findNodeByAccessibilityIdentifier("erased-middle"))
        #expect(updatedMiddle.absoluteFrame().minX == updatedLeading.absoluteFrame().maxX + 7)
    }

    @Test(arguments: [false, true])
    func erasedCustomLayoutLaysOutOnEveryParentUpdate(doublyErased: Bool) async {
        let model = ErasedLayoutModel()
        model.custom = true
        model.doublyErased = doublyErased
        let counter = LayoutOptimizationCounter()
        let tester = ViewTester {
            ErasedLayoutRoot(model: model, counter: counter)
        }
        .setSize(Size(width: 300, height: 200))
        .performLayout()

        let placementsBefore = counter.customPlacements
        model.title = "Changed"
        for _ in 0..<4 {
            await Task.yield()
        }
        tester.performLayout()

        #expect(counter.customPlacements > placementsBefore)
    }
}

@MainActor
private final class LayoutOptimizationCounter {
    var geometryBuilds = 0
    var layoutPasses = 0
    var sizeThatFitsCalls = 0
    var updatePasses = 0
    var environmentApplications = 0
    var customPlacements = 0

    func recordGeometryBuild(size: Size) -> Size {
        geometryBuilds += 1
        return size
    }
}

@MainActor
private final class GeometryFrameRecorder {
    var localFrame = Rect.zero
    var globalFrame = Rect.zero
    var namedFrame = Rect.zero
    var size = Size.zero
}

@MainActor
private final class LeafStateRecorder {
    var binding: Binding<Int>?
    var renderedValues: [Int] = []

    func record(value: Int, binding: Binding<Int>) {
        self.binding = binding
        self.renderedValues.append(value)
    }
}

@Observable
@MainActor
private final class InspectorLikeModel {
    var selection = "a"
    var detail = 0
    @ObservationIgnored var lastRenderedSelection = ""
    @ObservationIgnored var lastRenderedDetail = -1
}

private struct InspectorLikeView: View {
    let model: InspectorLikeModel
    let counter: LayoutOptimizationCounter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.selection.uppercased())
            section {
                let _ = counter.recordGeometryBuild(size: .zero)
                let _ = model.lastRenderedSelection = model.selection
                let _ = model.lastRenderedDetail = model.detail
                ForEach(0..<3, id: \.self) { index in
                    Text("\(model.selection) \(index)")
                }
            }
        }
    }

    private func section<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("COMPONENTS")
            content()
        }
        .padding(4)
    }
}

@Observable
@MainActor
private final class StableSizeObservableModel {
    var value = 0
}

@Observable
@MainActor
private final class GeometryReaderObservableModel {
    var showsPopup = false
}

@Observable
@MainActor
private final class NestedObservablePanelModel {
    var showPanel = true
}

@Observable
@MainActor
private final class ObservableLayoutPriorityModel {
    var primaryIsHighPriority = true
}

@Observable
@MainActor
private final class ObservableKeyedOrderModel {
    var items = [1, 2]
}

@Observable
@MainActor
private final class ObservableFrameRuleModel {
    var isExpanded = false
}

@Observable
@MainActor
private final class ObservableFrameAlignmentModel {
    var isTrailing = false
}

@MainActor
private final class StableSizeObservableRecorder {
    var renderedValues: [Int] = []

    func record(value: Int) {
        renderedValues.append(value)
    }
}

private struct GeometryFrameProbe: View, ViewNodeBuilder {
    let recorder: GeometryFrameRecorder
    let localFrame: Rect
    let globalFrame: Rect
    let namedFrame: Rect
    let size: Size

    var body: Never {
        fatalError("This fixture builds its node directly")
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        recorder.localFrame = localFrame
        recorder.globalFrame = globalFrame
        recorder.namedFrame = namedFrame
        recorder.size = size
        return GeometryFrameProbeNode(content: self)
    }
}

private final class GeometryFrameProbeNode: ViewNode {
    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }
}

private struct CountingFixedView: View, ViewNodeBuilder {
    let counter: LayoutOptimizationCounter
    let size: Size

    var body: Never {
        fatalError("This fixture builds its node directly")
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        CountingFixedViewNode(content: self, counter: counter, size: size)
    }
}

private final class CountingFixedViewNode: ViewNode {
    private let counter: LayoutOptimizationCounter
    private var fixedSize: Size

    init(content: CountingFixedView, counter: LayoutOptimizationCounter, size: Size) {
        self.counter = counter
        self.fixedSize = size
        super.init(content: content)
    }

    override func update(from newNode: ViewNode) {
        if let other = newNode as? CountingFixedViewNode {
            self.fixedSize = other.fixedSize
        }
        counter.updatePasses += 1
        super.update(from: newNode)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        counter.sizeThatFitsCalls += 1
        return fixedSize
    }

    override func performLayout() {
        counter.layoutPasses += 1
        super.performLayout()
    }
}

private struct StatefulLayoutOptimizationView: View {
    let counter: LayoutOptimizationCounter
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            Button("toggle") {
                expanded.toggle()
            }
            .frame(width: 100, height: 40)
            .accessibilityIdentifier("toggle")

            CountingFixedView(
                counter: counter,
                size: Size(width: 80, height: expanded ? 80 : 30)
            )
            .accessibilityIdentifier("state-child")
        }
    }
}

private struct StableSizeStateLeaf: View {
    let recorder: LeafStateRecorder
    let counter: LayoutOptimizationCounter

    @State private var value = 0

    var body: some View {
        let _ = recorder.record(value: value, binding: $value)
        CountingFixedView(counter: counter, size: Size(width: 80, height: 30))
            .accessibilityIdentifier("stable-state-leaf")
    }
}

/// Rebuilds a list of unchanged rows whenever its state changes, like a hierarchy highlighting a selection.
private struct AnimatedSelectionList: View {
    let recorder: LeafStateRecorder
    let rowCounter: LayoutOptimizationCounter

    @State private var selection = 0

    var body: some View {
        let _ = recorder.record(value: selection, binding: $selection)
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { _ in
                HStack(spacing: 0) {
                    CountingFixedView(counter: rowCounter, size: Size(width: 120, height: 20))
                }
            }
            CountingFixedView(counter: LayoutOptimizationCounter(), size: Size(width: 40, height: 20))
                .opacity(selection == 0 ? 1 : 0.5)
        }
    }
}

/// Rows built from identical values on every render, except row 2, which grows when the selection is 2.
private struct StableRowsSelectionList: View {
    let recorder: LeafStateRecorder
    let rowCounter: LayoutOptimizationCounter

    @State private var selection = 0

    var body: some View {
        let _ = recorder.record(value: selection, binding: $selection)
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { index in
                HStack(spacing: 4) {
                    StableLeafView(counter: rowCounter, size: Size(width: 120, height: index == 2 && selection == 2 ? 50 : 20))
                        .accessibilityIdentifier("stable-row-leaf-\(index)")
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("stable-row-\(index)")
            }
            StableLeafView(counter: LayoutOptimizationCounter(), size: Size(width: 60, height: 20))
                .opacity(selection == 0 ? 1 : 0.5)
                .accessibilityIdentifier("stable-rows-marker")
        }
    }
}

private struct GeometryReaderStateHost: View {
    let recorder: LeafStateRecorder
    let counter: LayoutOptimizationCounter

    @State private var value = 0

    var body: some View {
        let _ = recorder.record(value: value, binding: $value)
        GeometryReader { _ in
            VStack(spacing: 0) {
                EnvironmentCountingLeaf(counter: counter)
            }
        }
    }
}

private struct EnvironmentCountingLeaf: View, ViewNodeBuilder {
    let counter: LayoutOptimizationCounter

    var body: Never {
        fatalError("This fixture builds its node directly")
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        EnvironmentCountingLeafNode(content: self, counter: counter)
    }
}

private final class EnvironmentCountingLeafNode: ViewNode {
    private let counter: LayoutOptimizationCounter

    init(content: EnvironmentCountingLeaf, counter: LayoutOptimizationCounter) {
        self.counter = counter
        super.init(content: content)
    }

    override func applyResolvedEnvironmentSilently(_ environment: EnvironmentValues) {
        counter.environmentApplications += 1
        super.applyResolvedEnvironmentSilently(environment)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        Size(width: 40, height: 20)
    }
}

/// Rows built from identical values on every render, each wrapped in a custom view with a background and overlay.
private struct StableDecoratedRowsList: View {
    let recorder: LeafStateRecorder
    let rowCounter: LayoutOptimizationCounter

    @State private var selection = 0

    var body: some View {
        let _ = recorder.record(value: selection, binding: $selection)
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                StableDecoratedRow(counter: rowCounter)
            }
            StableLeafView(counter: LayoutOptimizationCounter(), size: Size(width: 60, height: 20))
                .opacity(selection == 0 ? 1 : 0.5)
        }
    }
}

private struct StableDecoratedRow: View {
    let counter: LayoutOptimizationCounter

    var body: some View {
        HStack(spacing: 4) {
            StableLeafView(counter: counter, size: Size(width: 120, height: 20))
        }
        .padding(2)
        .background {
            StableLeafView(counter: counter, size: Size(width: 10, height: 10))
        }
        .overlay {
            StableLeafView(counter: counter, size: Size(width: 10, height: 10))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StableRowsTextLabel: View {
    let recorder: LeafStateRecorder

    @State private var value = 0

    var body: some View {
        let _ = recorder.record(value: value, binding: $value)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(value == 0 ? "Short" : "A considerably longer label")
                    .accessibilityIdentifier("stable-rows-label")
            }
            .padding(4)
        }
    }
}

/// A leaf that, like the engine's own leaves, relays out only when its size input changes.
private struct StableLeafView: View, ViewNodeBuilder {
    let counter: LayoutOptimizationCounter
    let size: Size

    var body: Never {
        fatalError("This fixture builds its node directly")
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        StableLeafViewNode(content: self, counter: counter, size: size)
    }
}

private final class StableLeafViewNode: ViewNode {
    private let counter: LayoutOptimizationCounter
    private var fixedSize: Size

    override var requiresLayoutOnEveryUpdate: Bool { false }

    init(content: StableLeafView, counter: LayoutOptimizationCounter, size: Size) {
        self.counter = counter
        self.fixedSize = size
        super.init(content: content)
    }

    override func update(from newNode: ViewNode) {
        if let other = newNode as? StableLeafViewNode, other.fixedSize != fixedSize {
            fixedSize = other.fixedSize
            markNeedsLayout()
        }
        counter.updatePasses += 1
        super.update(from: newNode)
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        counter.sizeThatFitsCalls += 1
        return fixedSize
    }

    override func performLayout() {
        counter.layoutPasses += 1
        super.performLayout()
    }
}

private struct StableSizeSwappingStateLeaf: View {
    let recorder: LeafStateRecorder
    let counter: LayoutOptimizationCounter

    @State private var value = 0

    var body: some View {
        let _ = recorder.record(value: value, binding: $value)
        if value == 0 {
            CountingFixedView(counter: counter, size: Size(width: 80, height: 30))
                .accessibilityIdentifier("stable-swap-a")
        } else {
            CountingFixedView(counter: counter, size: Size(width: 80, height: 30))
                .accessibilityIdentifier("stable-swap-b")
        }
    }
}

private struct StableSizeObservableLeaf: View {
    let model: StableSizeObservableModel
    let recorder: StableSizeObservableRecorder
    let counter: LayoutOptimizationCounter

    var body: some View {
        let _ = recorder.record(value: model.value)
        VStack(spacing: 0) {
            CountingFixedView(counter: counter, size: Size(width: 80, height: 30))
                .accessibilityIdentifier("stable-observable-leaf")
        }
    }
}

private struct NestedObservableInvalidationRoot: View {
    let model: NestedObservablePanelModel
    let topCounter: LayoutOptimizationCounter
    let workspaceCounter: LayoutOptimizationCounter

    var body: some View {
        VStack(spacing: 0) {
            CountingFixedView(counter: topCounter, size: Size(width: 320, height: 40))
                .accessibilityIdentifier("unchanged-topbar")

            NestedObservableInvalidationWorkspace(model: model, counter: workspaceCounter)
                .frame(width: 320, height: 200)
                .accessibilityIdentifier("workspace")
        }
    }
}

private struct NestedObservableInvalidationWorkspace: View {
    let model: NestedObservablePanelModel
    let counter: LayoutOptimizationCounter

    var body: some View {
        HStack(spacing: 0) {
            if model.showPanel {
                CountingFixedView(counter: counter, size: Size(width: 80, height: 200))
                    .accessibilityIdentifier("left-panel")
            }

            CountingFixedView(counter: counter, size: Size(width: model.showPanel ? 240 : 320, height: 200))
                .accessibilityIdentifier("main-panel")
        }
    }
}

private struct ObservableLayoutPriorityView: View {
    let model: ObservableLayoutPriorityModel

    var body: some View {
        HStack(spacing: 0) {
            EmptyView()
                .frame(height: 20)
                .frame(maxWidth: .infinity)
                .layoutPriority(model.primaryIsHighPriority ? 1 : 0)
                .accessibilityIdentifier("priority-primary")
            EmptyView()
                .frame(height: 20)
                .frame(maxWidth: .infinity)
                .layoutPriority(model.primaryIsHighPriority ? 0 : 1)
                .accessibilityIdentifier("priority-secondary")
        }
    }
}

private struct ObservableKeyedOrderView: View {
    let model: ObservableKeyedOrderModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(model.items, id: \.self) { item in
                EmptyView()
                    .frame(width: item == 1 ? 80 : 120, height: 40)
                    .accessibilityIdentifier("ordered-\(item)")
            }
        }
    }
}

private struct ObservableFrameRuleView: View {
    let model: ObservableFrameRuleModel

    var body: some View {
        HStack(spacing: 0) {
            EmptyView()
                .frame(width: model.isExpanded ? 120 : 80, height: 40)
                .accessibilityIdentifier("dynamic-frame")
            Spacer()
        }
        .frame(width: 300, height: 40)
    }
}

private struct ObservableFrameAlignmentView: View {
    let model: ObservableFrameAlignmentModel

    var body: some View {
        EmptyView()
            .frame(width: 40, height: 40)
            .accessibilityIdentifier("alignment-child")
            .frame(
                width: 200,
                height: 40,
                alignment: model.isTrailing ? .trailing : .leading
            )
    }
}

@Observable
@MainActor
private final class ParentRebuildModel {
    var title = "Initial"
    var rowHeight: Float = 10
}

/// A root whose body reads the model, above a static panel of nested stacks.
private struct ParentRebuildRoot: View {
    let model: ParentRebuildModel
    let counter: LayoutOptimizationCounter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.title)
                .frame(width: 200, height: 30)
                .accessibilityIdentifier("parent-rebuild-title-\(model.title)")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<12, id: \.self) { column in
                            ParentRebuildCell(counter: counter, height: model.rowHeight)
                                .padding(0)
                                .accessibilityIdentifier("parent-rebuild-row-\(row)-\(column)")
                        }
                    }
                }
            }
        }
    }
}

/// A cell whose body reads the environment, so an environment change rebuilds it.
private struct ParentRebuildCell: View {
    let counter: LayoutOptimizationCounter
    let height: Float
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        // Reading the environment subscribes this view to it.
        _ = layoutDirection
        return CountingFixedView(counter: counter, size: Size(width: 20, height: height))
    }
}

@Observable
@MainActor
private final class ErasedLayoutModel {
    var title = "Initial"
    var vertical = false
    var spacing: Float = 0
    var custom = false
    var doublyErased = false
}

/// Places its subviews in a row and counts placements; a custom layout may read state outside its values.
private struct CountingCustomLayout: Layout {
    typealias AnimatableData = EmptyAnimatableData
    let counter: LayoutOptimizationCounter

    func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        counter.customPlacements += 1
        var x = bounds.minX
        for subview in subviews {
            subview.place(at: Point(x, bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: 10, height: 10))
            x += 10
        }
    }
}

/// A root whose body reads the model and lays its children out with an erased layout chosen from it.
private struct ErasedLayoutRoot: View {
    let model: ErasedLayoutModel
    let counter: LayoutOptimizationCounter

    private var layout: AnyLayout {
        let layout: AnyLayout
        if model.custom {
            layout = AnyLayout(CountingCustomLayout(counter: counter))
        } else if model.vertical {
            layout = AnyLayout(VStackLayout(spacing: model.spacing))
        } else {
            layout = AnyLayout(HStackLayout(spacing: model.spacing))
        }
        return model.doublyErased ? AnyLayout(layout) : layout
    }

    var body: some View {
        let _ = model.title
        layout {
            CountingFixedView(counter: counter, size: Size(width: 10, height: 10))
                .accessibilityIdentifier("erased-leading")
            CountingFixedView(counter: counter, size: Size(width: 10, height: 10))
                .accessibilityIdentifier("erased-middle")
            Spacer()
                .background(CountingFixedView(counter: counter, size: Size(width: 1, height: 1)))
            CountingFixedView(counter: counter, size: Size(width: 10, height: 10))
                .accessibilityIdentifier("erased-trailing")
        }
    }
}
