import AdaECS
@_spi(Internal) @testable import AdaInput
import Testing

@Suite("Platform Gamepad Input")
@MainActor
struct PlatformGamepadInputTests {
    @Test func repeatedConnectionPreservesHeldActions() async throws {
        let world = World()
        var input = Input(gameControllerEngine: nil)
        try input.setInputActions([InputAction(name: "Jump", bindings: [.gamepadButton(.a)])])
        world.insertResource(input)
        world.addSystem(InputEventParseSystem.self)
        let resource = world.getRefResource(Input.self)
        let connected = GamepadConnectionEvent(gamepadId: 7, isConnected: true, gamepadInfo: nil, window: .empty, time: 0)
        resource.wrappedValue.receiveEvent(connected)
        resource.wrappedValue.receiveEvent(
            GamepadButtonEvent(gamepadId: 7, button: .a, isPressed: true, pressure: 1, window: .empty, time: 0)
        )
        await world.runScheduler(.update)
        #expect(resource.wrappedValue.isActionJustPressed("Jump"))

        resource.wrappedValue.removeEvents()
        resource.wrappedValue.receiveEvent(connected)
        await world.runScheduler(.update)
        #expect(resource.wrappedValue.isActionPressed("Jump"))
        #expect(!resource.wrappedValue.isActionJustReleased("Jump"))
        #expect(!resource.wrappedValue.isActionJustPressed("Jump"))
    }
}
