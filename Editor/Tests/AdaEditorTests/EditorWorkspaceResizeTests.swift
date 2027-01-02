@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) import AdaUI
import Math
import Observation
import Testing

@testable import AdaEditor

@Suite("Workspace panel resizing", .serialized)
@MainActor
struct EditorWorkspaceResizeTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "WorkspaceResizeTests")))
        }
    }

    @Test("collapsed panels release their dividers", arguments: [Float(-100), 0, 1, 179])
    func undersizedPanelsCollapse(width: Float) {
        let layout = layout(size: Size(width: 1200, height: 700), left: width, right: width, bottom: 71)
        #expect(!layout.showsLeftPanel)
        #expect(!layout.showsRightPanel)
        #expect(!layout.showsBottomPanel)
        #expect(layout.mainPanelWidth == 1200)
        #expect(layout.mainPanelHeight == 700)
    }

    @Test("minimum usable dimensions remain visible")
    func minimumDimensions() {
        let layout = layout(size: Size(width: 1200, height: 700), left: 180, right: 220, bottom: 72)
        #expect(layout.showsLeftPanel && layout.showsRightPanel && layout.showsBottomPanel)
        #expect(layout.leftPanelWidth == 180)
        #expect(layout.rightPanelWidth == 220)
        #expect(layout.bottomPanelHeight == 72)
    }

    #if os(macOS) || os(Windows) || os(Linux)
    @Test("desktop workspace dividers leave a one-point seam and retain a wider drag target")
    func desktopDividerSeams() async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = makeContainer(model)
        await settle(container)

        let left = try container.uiNode(matching: .accessibilityIdentifier("test.left")).absoluteFrame
        let main = try container.uiNode(matching: .accessibilityIdentifier("test.main")).absoluteFrame
        let right = try container.uiNode(matching: .accessibilityIdentifier("test.right")).absoluteFrame
        let bottom = try container.uiNode(matching: .accessibilityIdentifier("test.bottom")).absoluteFrame
        let leftHandle = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Workspace.ResizeLeft")).absoluteFrame
        let bottomHandle = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Workspace.ResizeBottom")).absoluteFrame

        #expect(main.minX - left.maxX == 1)
        #expect(right.minX - main.maxX == 1)
        #expect(bottom.minY - main.maxY == 1)
        #expect(leftHandle.width == 8)
        #expect(bottomHandle.height == 8)
        #expect(bottom.minX == main.minX)
        #expect(bottom.maxX == main.maxX)
        #expect(left.maxY == bottom.maxY && right.maxY == bottom.maxY)
    }
    #endif

    @Test("resize highlight follows hover and stays visible throughout dragging", arguments: [true, false])
    func resizeHighlight(horizontal: Bool) async throws {
        let container = UIContainerView(
            rootView: ZStack {
                EditorResizeHandle(axis: horizontal ? .horizontal : .vertical)
                    .frame(width: horizontal ? 8 : 200, height: horizontal ? 200 : 8)
                    .accessibilityIdentifier("test.handle")
            }
            .frame(width: 200, height: 200)
            .theme(.adaEditor)
        )
        container.frame = Rect(x: 0, y: 0, width: 200, height: 200)
        container.bounds.size = container.frame.size
        await settle(container)
        let highlight = UINodeSelector.accessibilityIdentifier("AdaEditor.ResizeHandle.Highlight")
        let handle = try container.uiNode(matching: .accessibilityIdentifier("test.handle")).absoluteFrame
        let center = Point(handle.midX, handle.midY)
        #expect(container.uiFindNodes(matching: highlight).isEmpty)

        container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: center, phase: .changed, modifierKeys: [], time: 0))
        await settle(container)
        let line = try container.uiNode(matching: highlight).absoluteFrame
        #expect(line.width == (horizontal ? 3 : 192))
        #expect(line.height == (horizontal ? 192 : 3))

        let outside = Point(10, 10)
        container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: outside, phase: .changed, modifierKeys: [], time: 0))
        await settle(container)
        #expect(container.uiFindNodes(matching: highlight).isEmpty)

        container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: center, phase: .changed, modifierKeys: [], time: 0))
        await settle(container)
        for (phase, point) in [(MouseEvent.Phase.began, center), (.changed, outside)] {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            await settle(container)
        }
        #expect(!container.uiFindNodes(matching: highlight).isEmpty)
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: outside, phase: .ended, modifierKeys: [], time: 0))
        await settle(container)
        #expect(container.uiFindNodes(matching: highlight).isEmpty)
    }

    @Test("panels and dividers fit even a tiny workspace", arguments: [Float(0), 1, 7, 8, 100, 187, 188, 219, 220, 227, 228, 400, 416, 600])
    func constrainedWorkspaceFits(extent: Float) {
        let layout = layout(size: Size(width: extent, height: extent))
        #if os(macOS) || os(Windows) || os(Linux)
        let divider: Float = 1
        #else
        let divider: Float = 8
        #endif
        let horizontalHandles = Float((layout.showsLeftPanel ? 1 : 0) + (layout.showsRightPanel ? 1 : 0)) * divider
        let verticalHandle: Float = layout.showsBottomPanel ? divider : 0
        #expect(abs(layout.leftPanelWidth + layout.mainPanelWidth + layout.rightPanelWidth + horizontalHandles - extent) < 0.001)
        #expect(abs(layout.mainPanelHeight + layout.bottomPanelHeight + verticalHandle - extent) < 0.001)
        #expect(!layout.showsLeftPanel || layout.leftPanelWidth >= 180)
        #expect(!layout.showsRightPanel || layout.rightPanelWidth >= 220)
        #expect(!layout.showsBottomPanel || layout.bottomPanelHeight >= 72)
    }

    @Test("window shrinking removes panel content and expanding restores it")
    func windowResize() async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = makeContainer(model)
        _ = try container.uiNode(matching: .accessibilityIdentifier("test.right"))
        container.frame.size = Size(width: 100, height: 100)
        container.bounds.size = container.frame.size
        await settle(container)
        for panel in ["left", "right", "bottom"] {
            #expect(throws: (any Error).self) {
                try container.uiNode(matching: .accessibilityIdentifier("test.\(panel)"))
            }
        }
        #expect(try container.uiNode(matching: .accessibilityIdentifier("test.main")).absoluteFrame.size == Size(width: 100, height: 100))
        container.frame.size = Size(width: 1200, height: 700)
        container.bounds.size = container.frame.size
        await settle(container)
        for panel in ["left", "right", "bottom"] {
            _ = try container.uiNode(matching: .accessibilityIdentifier("test.\(panel)"))
        }
    }

    @Test("A captured divider uses the final release position", arguments: ["Left", "Right", "Bottom"], [false, true])
    func dividerAppliesReleasePosition(panel: String, touch: Bool) async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = makeContainer(model)
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Workspace.Resize\(panel)")
        let original = try container.uiNode(matching: selector)
        let start = Point(original.absoluteFrame.midX, original.absoluteFrame.midY)
        let offset = panel == "Left" ? Point(18, 0) : panel == "Right" ? Point(-18, 0) : Point(0, -18)
        let target = start + offset + offset
        if touch {
            container.onTouchesEvent([TouchEvent(window: .empty, location: start, phase: .began, time: 0)])
            container.onTouchesEvent([TouchEvent(window: .empty, location: start + offset, phase: .moved, time: 0)])
            await settle(container)
            container.onTouchesEvent([TouchEvent(window: .empty, location: target, phase: .ended, time: 0)])
        } else {
            for (phase, point) in [(MouseEvent.Phase.began, start), (.changed, start + offset), (.ended, target)] {
                container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
                await settle(container)
            }
        }
        await settle(container)
        let final = try container.uiNode(matching: selector)
        #expect(final.runtimeId == original.runtimeId)
        #expect(abs(final.absoluteFrame.midX - target.x) <= 1)
        #expect(abs(final.absoluteFrame.midY - target.y) <= 1)
    }

    @Test("divider drag collapses the panel and it can be reopened", arguments: ["Left", "Right", "Bottom"])
    func dragAndReopen(panel: String) async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let container = makeContainer(model)
        let original = try container.uiNode(matching: .accessibilityIdentifier("test.\(panel.lowercased())")).absoluteFrame
        let handle = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Workspace.Resize\(panel)")).absoluteFrame
        let start = Point(handle.midX, handle.midY)
        let delta = panel == "Left" ? Point(-240, 0) : panel == "Right" ? Point(280, 0) : Point(0, 160)
        for (phase, point) in [(MouseEvent.Phase.began, start), (.changed, start + delta), (.ended, start + delta)] {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            await settle(container)
        }
        #expect(throws: (any Error).self) {
            try container.uiNode(matching: .accessibilityIdentifier("test.\(panel.lowercased())"))
        }
        switch panel {
        case "Left":
            #expect(!model.showLeftPanel)
            model.showLeftPanel = true
        case "Right":
            #expect(!model.showRightPanel)
            model.showRightPanel = true
        default:
            #expect(!model.showBottomPanel)
            model.showBottomPanel = true
        }
        await settle(container)
        let reopened = try container.uiNode(matching: .accessibilityIdentifier("test.\(panel.lowercased())")).absoluteFrame
        #expect(reopened == original)
    }

    @Test("continuous divider drag retains panel bodies and follows every pointer movement", arguments: ["Left", "Right", "Bottom"], [false, true])
    func continuousDrag(panel: String, touch: Bool) async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        model.showBottomPanel = true
        let counter = ResizeBuildCounter()
        let container = UIContainerView(
            rootView: EditorWorkspaceView(
                viewModel: model,
                leftPanel: { ResizeBodyProbe(counter: counter).accessibilityIdentifier("probe.left") },
                mainPanel: { ResizeBodyProbe(counter: counter).accessibilityIdentifier("probe.main") },
                rightPanel: { ResizeBodyProbe(counter: counter).accessibilityIdentifier("probe.right") },
                bottomPanel: { ResizeBodyProbe(counter: counter).accessibilityIdentifier("probe.bottom") }
            )
        )
        container.frame = Rect(x: 0, y: 0, width: 1200, height: 700)
        container.bounds.size = container.frame.size
        await settle(container)
        let beforeBuilds = counter.builds
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Workspace.Resize\(panel)")
        let original = try container.uiNode(matching: selector)
        let start = Point(original.absoluteFrame.midX, original.absoluteFrame.midY)
        let originalMain = try container.uiNode(matching: .accessibilityIdentifier("probe.main"))
        let clock = ContinuousClock()
        let started = clock.now
        for (eventIndex, step) in (Array(0...20) + Array((0..<20).reversed())).enumerated() {
            let delta = Float(step * 3) * (panel == "Left" ? 1 : -1)
            let point = start + (panel == "Bottom" ? Point(0, delta) : Point(delta, 0))
            if touch {
                container.onTouchesEvent([TouchEvent(window: .empty, location: point, phase: eventIndex == 0 ? .began : .moved, time: 0)])
            } else {
                container.onMouseEvent(
                    MouseEvent(
                        window: RID(),
                        button: .left,
                        mousePosition: point,
                        phase: eventIndex == 0 ? .began : .changed,
                        modifierKeys: [],
                        time: 0
                    )
                )
            }
            await settle(container)
            let handle = try container.uiNode(matching: selector)
            #expect(handle.runtimeId == original.runtimeId)
            let actual = panel == "Bottom" ? handle.absoluteFrame.midY : handle.absoluteFrame.midX
            let expected = panel == "Bottom" ? point.y : point.x
            #expect(abs(actual - expected) < 0.001)
        }
        if touch {
            container.onTouchesEvent([TouchEvent(window: .empty, location: start, phase: .ended, time: 0)])
        } else {
            container.onMouseEvent(
                MouseEvent(
                    window: RID(),
                    button: .left,
                    mousePosition: start,
                    phase: .ended,
                    modifierKeys: [],
                    time: 0
                )
            )
        }
        await settle(container)
        #expect(counter.builds == beforeBuilds)
        #expect(try container.uiNode(matching: .accessibilityIdentifier("probe.main")).runtimeId == originalMain.runtimeId)
        print("Workspace \(panel) drag: \(started.duration(to: clock.now)), panel builds: \(counter.builds - beforeBuilds)")
    }

    @Test("right divider follows input without restarting other layouts", arguments: [false, true])
    func rightDividerPreservesStationaryLayout(animating: Bool) async throws {
        let model = EditorViewModel(project: nil)
        model.showLeftPanel = true
        model.showRightPanel = true
        let counter = ResizeLayoutCounter()
        let animation = ResizeAnimationState()
        let animatedView = UINodeSelector.accessibilityIdentifier("test.unrelatedAnimation")
        let container = UIContainerView(
            rootView: ZStack(anchor: .topLeading) {
                EditorWorkspaceView(
                    viewModel: model,
                    leftPanel: { ResizeLayoutProbe(counter: counter) { Color.red } },
                    mainPanel: { Color.blue },
                    rightPanel: { Color.green },
                    bottomPanel: { Color.gray }
                )
                ResizeAnimatedLayout(state: animation) {
                    Color.clear.accessibilityIdentifier("test.unrelatedAnimation")
                }
            }
        )
        container.frame = Rect(x: 0, y: 0, width: 1200, height: 700)
        container.bounds.size = container.frame.size
        await settle(container)
        let selector = UINodeSelector.accessibilityIdentifier("AdaEditor.Workspace.ResizeRight")
        let handle = try container.uiNode(matching: selector).absoluteFrame
        let start = Point(handle.midX, handle.midY)
        container.onMouseEvent(
            MouseEvent(window: RID(), button: .left, mousePosition: start, phase: .began, modifierKeys: [], time: 0)
        )
        await settle(container)
        let placements = counter.placements
        if animating {
            withAnimation(.linear(duration: 2)) { animation.offset = 200 }
            await settle(container)
        }
        let animationStart = try container.uiNode(matching: animatedView).absoluteFrame.minX
        let endpoint = start + Point(-40, 0)
        container.onMouseEvent(
            MouseEvent(window: RID(), button: .left, mousePosition: endpoint, phase: .changed, modifierKeys: [], time: 0)
        )
        await settle(container)
        #expect(try container.uiNode(matching: selector).absoluteFrame.midX == endpoint.x)
        if animating {
            let position = try container.uiNode(matching: animatedView).absoluteFrame.minX
            #expect(position > animationStart && position < 200)
        } else {
            #expect(counter.placements == placements)
        }
        container.onMouseEvent(
            MouseEvent(window: RID(), button: .left, mousePosition: endpoint, phase: .ended, modifierKeys: [], time: 0)
        )
    }

    private func layout(size: Size, left: Float = 260, right: Float = 300, bottom: Float = 180) -> EditorWorkspaceLayout {
        EditorWorkspaceLayout(
            size: size,
            showsLeftPanel: true,
            showsRightPanel: true,
            showsBottomPanel: true,
            requestedLeftPanelWidth: left,
            requestedRightPanelWidth: right,
            requestedBottomPanelHeight: bottom,
            fallbackLeftPanelWidth: 260,
            fallbackRightPanelWidth: 300
        )
    }

    private func makeContainer(_ model: EditorViewModel) -> UIContainerView<some View> {
        let container = UIContainerView(
            rootView: EditorWorkspaceView(
                viewModel: model,
                leftPanel: { Color.red.accessibilityIdentifier("test.left") },
                mainPanel: { Color.blue.accessibilityIdentifier("test.main") },
                rightPanel: { Color.green.accessibilityIdentifier("test.right") },
                bottomPanel: { Color.gray.accessibilityIdentifier("test.bottom") }
            )
        )
        container.frame = Rect(x: 0, y: 0, width: 1200, height: 700)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        return container
    }

    private func settle<V: View>(_ container: UIContainerView<V>) async {
        for _ in 0..<10 {
            await Task.yield()
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
    }
}

@MainActor
@Observable
private final class ResizeAnimationState {
    var offset: Float = 0
}

private struct ResizeAnimatedLayout: Layout {
    let state: ResizeAnimationState

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout Void) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        var proposal = ProposedViewSize.zero
        proposal.width = 10
        proposal.height = 10
        subviews.first?.place(
            at: Point(bounds.minX + state.offset, bounds.minY),
            anchor: .topLeading,
            proposal: proposal
        )
    }
}

@MainActor
private final class ResizeBuildCounter {
    var builds = 0
}

private struct ResizeBodyProbe: View {
    let counter: ResizeBuildCounter
    var body: some View {
        counter.builds += 1
        return Color.blue
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

@MainActor
private final class ResizeLayoutCounter {
    var placements = 0
}

private struct ResizeLayoutProbe: Layout {
    let counter: ResizeLayoutCounter

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout Void) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        counter.placements += 1
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}
