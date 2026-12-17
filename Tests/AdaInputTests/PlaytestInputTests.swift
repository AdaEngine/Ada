import AdaECS
@_spi(Internal) @testable import AdaInput
import AdaUtils
import Foundation
import Math
import Testing

@MainActor
@Suite
struct PlaytestInputTests {
    @Test
    func inspectionClearsHeldInputAndDropsNewControlsWhileRetainingGamepadConnections() async throws {
        let world = World()
        var input = Input(gameControllerEngine: nil)
        try input.setInputActions([InputAction(name: "jump", bindings: [.key(.space), .gamepadButton(.a)])])
        world.insertResource(input)
        world.addSystem(InputEventParseSystem.self)
        let state = world.getRefResource(Input.self)
        state.wrappedValue.receiveEvent(GamepadConnectionEvent(gamepadId: 1, isConnected: true, gamepadInfo: nil, window: .empty, time: 0))
        state.wrappedValue.receiveEvent(KeyEvent(window: .empty, keyCode: .space, modifiers: [], status: .down, time: 0, isRepeated: false))
        await world.runScheduler(.update)

        #expect(state.wrappedValue.isKeyPressed(.space))
        #expect(state.wrappedValue.isActionPressed("jump"))

        state.wrappedValue.setGameplayInputEnabled(false)
        state.wrappedValue.receiveEvent(GamepadConnectionEvent(gamepadId: 2, isConnected: true, gamepadInfo: nil, window: .empty, time: 1))
        state.wrappedValue.receiveEvent(GamepadButtonEvent(gamepadId: 1, button: .a, isPressed: true, pressure: 1, window: .empty, time: 1))
        state.wrappedValue.receiveEvent(KeyEvent(window: .empty, keyCode: .space, modifiers: [], status: .down, time: 1, isRepeated: false))
        await world.runScheduler(.update)

        #expect(!state.wrappedValue.isKeyPressed(.space))
        #expect(!state.wrappedValue.isActionPressed("jump"))
        #expect(state.wrappedValue.getConnectedGamepad(for: 1)?.isGamepadButtonPressed(.a) == false)
        #expect(state.wrappedValue.getConnectedGamepad(for: 2) != nil)

        state.wrappedValue.setGameplayInputEnabled(true)
        state.wrappedValue.receiveEvent(KeyEvent(window: .empty, keyCode: .space, modifiers: [], status: .down, time: 2, isRepeated: false))
        await world.runScheduler(.update)

        #expect(state.wrappedValue.isActionPressed("jump"))
    }

    @Test
    func pointerWaitsForANewGamePressAfterRelease() {
        let driver = PlaytestPointerDriver()
        var input = Input(gameControllerEngine: nil)
        input.attachPointerDriver(driver)
        input.setMouseMode(.captured)
        #expect(input.getMouseMode() == .captured)

        input.suspendGameplayPointerCapture()
        input.setMouseMode(.captured)
        #expect(input.getMouseMode() == .visible)

        input.receiveEvent(MouseEvent(window: .empty, button: .left, mousePosition: .zero, phase: .began, modifierKeys: [], time: 0))
        input.setMouseMode(.captured)
        #expect(input.getMouseMode() == .captured)
    }
}

@MainActor
private final class PlaytestPointerDriver: InputPointerDriver {
    private var owner: UUID?

    func requestMouseMode(_: Input.MouseMode, owner: UUID, window _: RID?) { self.owner = owner }
    func releaseMouseMode(owner: UUID) { if self.owner == owner { self.owner = nil } }
    func mouseMode(owner: UUID) -> Input.MouseMode { self.owner == owner ? .captured : .visible }
}
