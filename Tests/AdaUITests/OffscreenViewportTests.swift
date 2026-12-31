//
//  OffscreenViewportTests.swift
//  AdaEngine
//
//  Created by AdaEngine on 04.04.2026.
//

import AdaInput
@testable import AdaPlatform
@_spi(Internal) import AdaRender
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
final class MockViewportDelegate: OffscreenViewportDelegate {
    var renderTexture: Texture2D?
    var renderTextureDidChange: (@MainActor @Sendable () -> Void)?
    var renderFrameDidChange: (@MainActor @Sendable () -> Void)?
    var bootstrapCallCount = 0
    var tickCount = 0
    var lastTickDelta: AdaUtils.TimeInterval = 0
    var receivedInputEvents: [any InputEvent] = []
    var lastMousePosition: Point = .zero
    var lastSize: SizeInt = .zero
    var lastScaleFactor: Float = 0
    var renderingChanges: [Bool] = []

    func setRenderingEnabled(_ enabled: Bool) { renderingChanges.append(enabled) }

    func bootstrapIfNeeded() {
        bootstrapCallCount += 1
    }

    func shutdown() {
    }

    func tick(_ deltaTime: AdaUtils.TimeInterval) {
        tickCount += 1
        lastTickDelta = deltaTime
    }

    func receiveInputEvent(_ event: any InputEvent) {
        receivedInputEvents.append(event)
    }

    func updateMousePosition(_ position: Point) {
        lastMousePosition = position
    }

    func updateSize(_ size: SizeInt, scaleFactor: Float) {
        lastSize = size
        lastScaleFactor = scaleFactor
    }
}

@MainActor
private final class ViewportInteractionState {
    var isInteractive = true
}

@MainActor
private final class ViewportPresentationBuilds {
    var count = 0
}

private struct InteractiveViewport: View {
    let delegate: any OffscreenViewportDelegate
    let interaction: ViewportInteractionState

    var body: some View {
        OffscreenViewportView(delegate: delegate, isInteractive: interaction.isInteractive)
            .frame(width: 400, height: 300)
    }
}

@MainActor
@Suite(.serialized)
struct OffscreenViewportTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test("Completed viewport frames request presentation without rebuilding UI geometry")
    func completedFramesPreserveGeometry() {
        let delegate = MockViewportDelegate()
        let builds = ViewportPresentationBuilds()
        let tester = ViewTester {
            GeometryReader { _ in
                builds.count += 1
                return OffscreenViewportContainer(delegateFactory: { delegate }) { viewport in
                    OffscreenViewportView(delegate: viewport)
                }
            }
        }.setSize(Size(width: 400, height: 300)).performLayout()
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        tester.performLayout()
        let initialBuilds = builds.count
        _ = window.consumeNeedsDisplayInHierarchy()
        #expect(delegate.renderFrameDidChange != nil)
        for _ in 0..<5 {
            delegate.renderFrameDidChange?()
            #expect(window.consumePresentationRequest())
            #expect(!window.consumePresentationRequest())
            #expect(!window.consumeNeedsDisplayInHierarchy())
            tester.performLayout()
        }
        #expect(builds.count == initialBuilds)
    }

    @Test(arguments: [true, false])
    func inactiveWindowUpdatesAreOptOut(updatesWhenInactive: Bool) {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate, updatesWhenWindowInactive: updatesWhenInactive)
        }.setSize(Size(width: 400, height: 300)).performLayout()
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        tester.containerView.update(0.016)
        #expect(delegate.tickCount == (updatesWhenInactive ? 1 : 0))
        #expect(delegate.renderingChanges == (updatesWhenInactive ? [] : [false]))
        window.isActive = true
        tester.containerView.update(0.016)
        #expect(delegate.tickCount == (updatesWhenInactive ? 2 : 1))
        #expect(delegate.renderingChanges == (updatesWhenInactive ? [] : [false, true]))
        window.isActive = false
        tester.containerView.update(0.016)
        #expect(delegate.tickCount == (updatesWhenInactive ? 3 : 1))
        #expect(delegate.renderingChanges == (updatesWhenInactive ? [] : [false, true, false]))
    }

    @Test
    func pinchRoutesToHitViewportInLocalCoordinates() throws {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate).padding(20)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()
        let container = tester.containerView
        let window = RID()
        container.onReceiveEvent(PinchEvent(window: window, location: Point(100, 80), scale: 1, phase: .began, time: 0))
        container.onReceiveEvent(PinchEvent(window: window, location: Point(110, 90), scale: 2, phase: .changed, time: 1))
        container.onReceiveEvent(PinchEvent(window: window, location: Point(410, 310), scale: 2, phase: .ended, time: 2))
        let events = delegate.receivedInputEvents.compactMap { $0 as? PinchEvent }
        #expect(events.map(\.phase) == [.began, .changed, .ended])
        #expect(events.first?.location == Point(80, 60))
        let changed = try #require(events.first { $0.phase == .changed })
        #expect(changed.location == Point(90, 70))
        #expect(changed.scale == 2)
        container.onReceiveEvent(PinchEvent(window: window, location: Point(5, 5), scale: 1, phase: .began, time: 3))
        #expect(delegate.receivedInputEvents.count == 3)
    }

    @Test
    func scrollEvent_preservesTrackpadPrecisionAndLocalCoordinates() throws {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate).padding(20)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()
        let window = RID()

        for isPrecise in [true, false] {
            var event = MouseEvent(
                window: window,
                button: .scrollWheel,
                scrollDelta: Point(0.5, -1.5),
                mousePosition: Point(100, 80),
                phase: .changed,
                modifierKeys: [.shift],
                time: 1
            )
            event.hasPreciseScrollingDeltas = isPrecise
            tester.containerView.onMouseEvent(event)
        }

        let events = delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }
        #expect(events.map(\.hasPreciseScrollingDeltas) == [true, false])
        let event = try #require(events.first)
        #expect(event.button == .scrollWheel)
        #expect(event.mousePosition == Point(80, 60))
        #expect(event.scrollDelta == Point(0.5, -1.5))
        #expect(event.modifierKeys == [.shift])
        #expect(event.phase == .changed)
        #expect(event.window == window)
        #expect(event.time == 1)
    }

    @Test func relativeMotionSurvivesViewportCoordinateConversion() throws {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate).padding(20)
        }.setSize(Size(width: 400, height: 300)).performLayout()
        tester.containerView.onMouseEvent(
            MouseEvent(
                window: RID(),
                button: .none,
                motionDelta: [12, -7],
                mousePosition: [100, 80],
                phase: .changed,
                modifierKeys: [],
                time: 0
            )
        )
        let event = try #require(delegate.receivedInputEvents.first as? MouseEvent)
        #expect(event.mousePosition == [80, 60])
        #expect(event.motionDelta == [12, -7])
    }

    @Test
    func containerCreatesDelegate_onlyOnce() {
        var factoryCallCount = 0
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportContainer(
                delegateFactory: {
                    factoryCallCount += 1
                    return delegate
                },
                contentBuilder: { _ in
                    EmptyView()
                }
            )
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        #expect(factoryCallCount == 1)

        tester.invalidateContent()
        tester.performLayout()
        #expect(factoryCallCount == 1)
    }

    @Test
    func bootstrap_calledOnFirstLayout() {
        let delegate = MockViewportDelegate()

        _ = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        #expect(delegate.bootstrapCallCount == 1)
    }

    @Test
    func bootstrap_notCalledAgainOnRelayout() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.performLayout()
        tester.performLayout()

        #expect(delegate.bootstrapCallCount == 1)
    }

    @Test
    func tick_forwardedOnUpdate() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.advanceFrame(deltaTime: 0.016)

        #expect(delegate.tickCount >= 1)
    }

    @Test
    func tick_continuesAfterFirstLayout() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.advanceFrame(deltaTime: 0.016)
        let tickCountAfterFirstFrame = delegate.tickCount

        tester.advanceFrame(deltaTime: 0.016)

        #expect(tickCountAfterFirstFrame >= 1)
        #expect(delegate.tickCount > tickCountAfterFirstFrame)
    }

    @Test
    func tick_doesNotInvalidateDisplayWhenTextureIdentityIsStable() {
        let delegate = MockViewportDelegate()
        delegate.renderTexture = Texture2D.whiteTexture

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        _ = tester.containerView.consumeNeedsDisplay()
        tester.advanceFrame(deltaTime: 0.016)

        #expect(delegate.tickCount >= 1)
        #expect(!tester.containerView.needsDisplay)
    }

    @Test
    func sizeUpdate_reportedOnLayout() {
        let delegate = MockViewportDelegate()

        _ = ViewTester {
            OffscreenViewportView(delegate: delegate)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        #expect(delegate.lastSize.width > 0)
        #expect(delegate.lastSize.height > 0)
    }

    @Test
    func sizeUpdate_roundsPhysicalPixels() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 10.75, height: 8.25)
        }
        .setSize(Size(width: 40, height: 40))
        .performLayout()

        var environment = tester.containerView.rootEnvironmentValues()
        environment.scaleFactor = 2
        tester.containerView.updateEnvironment(environment)
        tester.containerView.viewTree.rootNode.place(
            in: .zero,
            anchor: .zero,
            proposal: ProposedViewSize(tester.containerView.frame.size)
        )

        #expect(delegate.lastSize == SizeInt(width: 22, height: 17))
        #expect(delegate.lastScaleFactor == 2)
    }

    @Test
    func renderTextureDidChange_invalidatesContainerDisplay() throws {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportContainer(
                delegateFactory: { delegate },
                contentBuilder: { d in
                    OffscreenViewportView(delegate: d)
                }
            )
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        _ = tester.containerView.consumeNeedsDisplay()
        let renderTextureDidChange = try #require(delegate.renderTextureDidChange)
        renderTextureDidChange()

        #expect(tester.containerView.needsDisplay)
    }

    @Test
    func renderTextureDidChange_rebuildsContainerContent() throws {
        let delegate = MockViewportDelegate()
        var placeholderStates: [Bool] = []

        _ = ViewTester {
            OffscreenViewportContainer(
                delegateFactory: { delegate },
                contentBuilder: { d in
                    let showsPlaceholder: Bool = {
                        let visible = d.renderTexture == nil
                        placeholderStates.append(visible)
                        return visible
                    }()
                    ZStack {
                        OffscreenViewportView(delegate: d)
                        if showsPlaceholder {
                            Text("Loading")
                        }
                    }
                }
            )
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        delegate.renderTexture = Texture2D.whiteTexture
        let renderTextureDidChange = try #require(delegate.renderTextureDidChange)
        renderTextureDidChange()

        #expect(placeholderStates.first == true)
        #expect(placeholderStates.count >= 2)
    }

    @Test
    func viewportTextureKeepsTheWholeWindowClipAndTouchAreaAtTripleScale() throws {
        let delegate = MockViewportDelegate()
        delegate.renderTexture = Texture2D.whiteTexture
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .environment(\.scaleFactor, 3)
        }
        .setSize(Size(width: 402, height: 752))
        .performLayout()
        #expect(delegate.lastSize == SizeInt(width: 1206, height: 2256))
        #expect(delegate.lastScaleFactor == 3)

        let context = UIGraphicsContext()
        tester.containerView.viewTree.rootNode.draw(with: context)
        guard case let .pushClipRect(clip) = try #require(context.getDrawCommands().first) else {
            Issue.record("Expected a viewport clip.")
            return
        }
        #expect(clip == Rect(x: 0, y: 0, width: 1206, height: 2256))
        #expect(tester.click(at: Point(400, 750)) != nil)
    }

    @Test
    func renderTexture_isClippedToViewportBounds() {
        let delegate = MockViewportDelegate()
        delegate.renderTexture = Texture2D.whiteTexture

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 200, height: 150)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        let context = UIGraphicsContext()
        tester.containerView.viewTree.rootNode.draw(with: context)

        let commands = context.getDrawCommands()
        guard commands.count == 3 else {
            Issue.record("Expected clip, texture draw, and clip restore commands.")
            return
        }
        guard case let .pushClipRect(clipRect) = commands[0] else {
            Issue.record("SceneView texture draw must begin with a clip rectangle.")
            return
        }
        guard case .drawQuad = commands[1] else {
            Issue.record("Expected the SceneView texture inside the clip rectangle.")
            return
        }
        guard case .popClipRect = commands[2] else {
            Issue.record("SceneView texture draw must restore the clip rectangle.")
            return
        }

        #expect(clipRect.size == Size(width: 200, height: 150))
    }

    @Test
    func viewport_isHitTestable() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 200, height: 150)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        let hitNode = tester.click(at: Point(100, 75))
        #expect(hitNode != nil)
    }

    @Test
    func mouseEvent_forwardedToDelegate() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 400, height: 300)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendMouseEvent(
            at: Point(200, 150),
            button: .left,
            phase: .began,
            time: 0
        )

        let mouseEvents = delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }
        #expect(!mouseEvents.isEmpty)
    }

    @Test
    func mouseEvent_coordinatesTranslatedToViewportLocal() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            HStack {
                Spacer().frame(width: 100)
                OffscreenViewportView(delegate: delegate)
                    .frame(width: 200, height: 150)
            }
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendMouseEvent(
            at: Point(200, 75),
            button: .left,
            phase: .began,
            time: 0
        )

        let mouseEvents = delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }
        if let event = mouseEvents.first {
            #expect(event.mousePosition.x >= 0)
            #expect(event.mousePosition.y >= 0)
        }
    }

    @Test
    func keyEvent_notForwardedBeforeActivation() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 400, height: 300)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendKeyEvent(.a)

        let keyEvents = delegate.receivedInputEvents.compactMap { $0 as? KeyEvent }
        #expect(keyEvents.isEmpty)
    }

    @Test
    func keyboardFocusActivatesAnOptedInViewport() {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate, activatesOnFocus: true)
                .frame(width: 400, height: 300)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendKeyEvent(.tab)
        tester.sendKeyEvent(.num4)

        let keys = delegate.receivedInputEvents.compactMap { ($0 as? KeyEvent)?.keyCode }
        #expect(keys.contains(.num4))
    }

    @Test
    func keyEvent_forwardedAfterMouseActivation() {
        let delegate = MockViewportDelegate()

        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate)
                .frame(width: 400, height: 300)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendMouseEvent(
            at: Point(200, 150),
            button: .left,
            phase: .began,
            time: 0
        )

        tester.sendKeyEvent(.b)

        let keyEvents = delegate.receivedInputEvents.compactMap { $0 as? KeyEvent }
        #expect(!keyEvents.isEmpty)
    }

    @Test(arguments: [true, false])
    func deactivationEndsWheelWithoutHeldButtons(endsBeforePause: Bool) {
        let delegate = MockViewportDelegate()
        let tester = ViewTester {
            OffscreenViewportView(delegate: delegate, updatesWhenWindowInactive: false)
        }.setSize(Size(width: 400, height: 300)).performLayout()
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        window.isActive = true
        tester.containerView.update(0.016)
        tester.sendMouseEvent(at: Point(200, 150), button: .scrollWheel, phase: .changed, time: 0)
        if endsBeforePause {
            tester.sendMouseEvent(at: Point(200, 150), button: .scrollWheel, phase: .ended, time: 0.01)
        }
        window.isActive = false
        tester.containerView.update(0.016)
        tester.containerView.update(0.016)
        window.isActive = true
        tester.containerView.update(0.016)
        tester.sendMouseEvent(at: Point(200, 150), button: .scrollWheel, phase: .changed, time: 0.1)
        let wheels = delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }.filter { $0.button == .scrollWheel }
        let expected: [MouseEvent.Phase] = endsBeforePause ? [.changed, .ended, .cancelled, .changed] : [.changed, .cancelled, .changed]
        #expect(wheels.map(\.phase) == expected)
    }

    @Test
    func wheelPhasesPreserveRightButtonCancellation() {
        let delegate = MockViewportDelegate()
        let interaction = ViewportInteractionState()
        let tester = ViewTester {
            InteractiveViewport(delegate: delegate, interaction: interaction)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        let point = Point(200, 150)
        tester.sendMouseEvent(at: point, button: .right, phase: .began, time: 0)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .began, time: 0.1)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .ended, time: 0.2)
        interaction.isInteractive = false
        tester.invalidateContent().performLayout()

        let buttons = delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }
        #expect(buttons.filter { $0.button == .right }.map(\.phase) == [.began, .cancelled])
    }

    @Test
    func disablingInteractionReleasesHeldInputAndStopsHitTesting() {
        let delegate = MockViewportDelegate()
        let interaction = ViewportInteractionState()
        let tester = ViewTester {
            InteractiveViewport(delegate: delegate, interaction: interaction)
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        tester.sendMouseEvent(at: Point(200, 150), button: .left, phase: .began, time: 0)
        tester.sendKeyEvent(.b, status: .down)
        interaction.isInteractive = false
        tester.invalidateContent().performLayout()

        #expect(delegate.receivedInputEvents.compactMap { $0 as? KeyEvent }.map(\.status) == [.down, .up])
        #expect(delegate.receivedInputEvents.compactMap { $0 as? MouseEvent }.map(\.phase) == [.began, .cancelled])
        #expect(tester.click(at: Point(200, 150)) == nil)
    }

    @Test
    func containerPassesDelegateToContent() {
        let delegate = MockViewportDelegate()
        var receivedDelegate: (any OffscreenViewportDelegate)?

        _ = ViewTester {
            OffscreenViewportContainer(
                delegateFactory: { delegate },
                contentBuilder: { d in
                    receivedDelegate = d
                    return OffscreenViewportView(delegate: d)
                }
            )
        }
        .setSize(Size(width: 400, height: 300))
        .performLayout()

        #expect(receivedDelegate != nil)
        #expect(receivedDelegate === delegate)
    }
}
