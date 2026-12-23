import AdaApp
import AdaECS
@_spi(Internal) @testable import AdaInput
import Math
import Testing

@MainActor
@Suite("Frame scroll vectors")
struct ScrollDeltaTests {
    private func scroll(
        _ delta: Vector2, precise: Bool = true, shifted: Bool = false, phase: MouseEvent.Phase = .changed
    ) -> MouseEvent {
        var event = MouseEvent(
            window: .empty,
            button: .scrollWheel,
            scrollDelta: delta,
            mousePosition: .zero,
            phase: phase,
            modifierKeys: shifted ? .shift : [],
            time: 0
        )
        event.hasPreciseScrollingDeltas = precise
        return event
    }

    @Test func filtersEachEventAndPreservesNamedWheelActions() async {
        let world = World()
        let app = AppWorlds(main: world)
        InputPlugin(actions: [InputAction(name: "WheelUp", bindings: [.mouseScroll(.positive)])]).setup(in: app)
        let input = world.getRefResource(Input.self)
        let captured = scroll([10, 10], shifted: true)
        for event in [
            scroll([1, 0.75]), scroll([-0.5, -0.25]), scroll([0, -0.5], shifted: true),
            scroll([-3, 2], precise: false), scroll([4, 1], precise: false, shifted: true),
            scroll([8, 8], phase: .cancelled), scroll([.nan, 1]), scroll([1, .infinity]), captured
        ] {
            input.wrappedValue.receiveEvent(event)
        }
        await world.runScheduler(.preUpdate)
        input.wrappedValue.blockScenePicking(for: captured)
        let frame = input.wrappedValue
        #expect(frame.getScrollDelta() == [1.5, 3])
        #expect(frame.getScrollDelta(precise: true, shifted: false) == [0.5, 0.5])
        #expect(frame.getScrollDelta(precise: true, shifted: true) == [0, -0.5])
        #expect(frame.getScrollDelta(precise: false, shifted: false) == [-3, 2])
        #expect(frame.getScrollDelta(precise: false, shifted: true) == [4, 1])
        #expect(frame.getScrollDelta() == [1.5, 3])
        #expect(frame.isActionPressed("WheelUp"))

        await world.runScheduler(.postUpdate)
        await world.runScheduler(.preUpdate)
        #expect(input.wrappedValue.getScrollDelta() == .zero)
        #expect(input.wrappedValue.getScrollDelta(precise: true, shifted: false) == .zero)
        #expect(input.wrappedValue.isActionJustReleased("WheelUp"))
    }

    @Test func modalBlocksGameplayWithoutRemovingHorizontalWheelInput() {
        var input = Input(gameControllerEngine: nil)
        input.receiveEvent(scroll([3, 0]))
        input.flushPendingEvents()
        #expect(input.getScrollDelta() == [3, 0])
        input.consumeUIActions(modal: true, textInput: false, focusedButton: false)
        #expect(input.getScrollDelta() == .zero)
        #expect(input.getInputEvents().count == 1)
    }
}
