import AdaInput
@testable import AdaPlatform
@_spi(Internal) @testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
@Suite
struct PrimaryInteractionTests {
    @Test(arguments: [true, false])
    func inspectionIsReadOnlyAndDispatchNotifiesAncestorsOnce(touch: Bool) throws {
        try Application.prepareForTest()
        var calls: [String] = []
        let container = UIContainerView(
            rootView: Button { calls.append("button") } label: {
                Color.blue.frame(width: 120, height: 52)
            }
            .onPrimaryInteraction { calls.append("row") }
            .padding(8)
            .onPrimaryInteraction { calls.append("panel") }
        )
        container.frame = Rect(x: 0, y: 0, width: 200, height: 100)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let center = Point(100, 50)
        func mouse(_ button: MouseButton, _ phase: MouseEvent.Phase, time: Float = 0) -> MouseEvent {
            MouseEvent(
                window: .empty,
                button: button,
                mousePosition: center,
                phase: phase,
                modifierKeys: [],
                time: time
            )
        }
        let down = mouse(.left, .began)
        _ = container.uiTreeRoots()
        _ = container.uiHitTest(at: center)
        _ = container.hitTest(center, with: down)
        _ = container.hitTest(center, with: TouchEvent(window: .empty, location: center, phase: .began, time: 0))
        #expect(calls.isEmpty, "A query must not activate any controls")

        for phase in [MouseEvent.Phase.began, .ended] {
            container.onMouseEvent(mouse(.right, phase))
        }
        #expect(calls.isEmpty)

        if touch {
            container.onTouchesEvent([TouchEvent(window: .empty, location: center, phase: .began, time: 1)])
        } else {
            container.onMouseEvent(down)
        }
        #expect(calls == ["row", "panel"])
        if touch {
            container.onTouchesEvent([TouchEvent(window: .empty, location: center, phase: .ended, time: 1.1)])
        } else {
            container.onMouseEvent(mouse(.left, .ended, time: 0.1))
        }
        #expect(calls == ["row", "panel", "button"])
    }
}
