import AdaECS
@_spi(Internal) @testable import AdaInput
import Testing

@Suite("Platform Gamepad Sampling")
@MainActor
struct PlatformGamepadSamplingTests {
    @MainActor
    private final class RecordedSource: PlatformGamepadSource {
        var devices: [GamepadSample] = []
        var pending: [GamepadSample] = []

        func samples() -> [GamepadSample] { devices }

        func transitions() -> [GamepadSample] {
            let changes = pending
            pending.removeAll()
            return changes
        }

        func discardTransitions() { pending.removeAll() }
    }

    private func world(source: RecordedSource) throws -> World {
        let world = World()
        var input = Input(gameControllerEngine: nil)
        input.platformGamepads = PlatformGamepadInput(source: source)
        try input.setInputActions([
            InputAction(name: "Jump", bindings: [.gamepadButton(.a)]),
            InputAction(name: "MoveUp", bindings: [.gamepadAxis(.leftStickY, .positive)]),
            InputAction(name: "Boost", bindings: [.gamepadButton(.leftTriggerButton)])
        ])
        world.insertResource(input)
        world.addSystem(InputEventParseSystem.self)
        return world
    }

    private func frame(_ world: World) async throws -> Input {
        world.getRefResource(Input.self).wrappedValue.removeEvents()
        await world.runScheduler(.update)
        return try #require(world.getResource(Input.self))
    }

    @Test func startupDeliversDeviceBeforeControlsAndSampleChangesOnce() async throws {
        let source = RecordedSource()
        var device = GamepadSample(id: 8, info: GamepadInfo(name: "Pad", type: nil))
        device.buttons = [.a, .leftTriggerButton]
        device.axes = [.leftStickY: 0.75, .leftTrigger: 0.6]
        source.devices = [device]
        let world = try world(source: source)

        var input = try await frame(world)
        #expect(input.getInputEvents().first is GamepadConnectionEvent)
        #expect(input.getConnectedGamepad(for: 8)?.getAxisValue(.leftStickY) == 0.75)
        #expect(input.getConnectedGamepad(for: 8)?.getAxisValue(.leftTrigger) == 0.6)
        #expect(input.isActionJustPressed("Jump"))
        #expect(input.isActionJustPressed("MoveUp"))
        #expect(input.isActionJustPressed("Boost"))

        input = try await frame(world)
        #expect(input.getInputEvents().isEmpty)
        #expect(!input.isActionJustPressed("Jump"))
        #expect(input.isActionPressed("Jump"))

        source.devices[0].buttons.removeAll()
        source.devices[0].axes.removeAll()
        input = try await frame(world)
        #expect(input.getConnectedGamepad(for: 8)?.getAxisValue(.leftStickY) == 0)
        #expect(input.isActionJustReleased("Jump"))
        #expect(input.isActionJustReleased("MoveUp"))
        #expect(input.isActionJustReleased("Boost"))
    }

    @Test func disconnectClearsOnlyRemovedDeviceAndAcceptsReconnection() async throws {
        let source = RecordedSource()
        let world = try world(source: source)
        let first = GamepadSample(id: 1, info: GamepadInfo(name: "First", type: nil), buttons: [.a])
        let second = GamepadSample(id: 2, info: GamepadInfo(name: "Second", type: nil), buttons: [.a, .leftTriggerButton])
        source.devices = [first, second]
        var input = try await frame(world)
        #expect(input.getConnectedGamepads().count == 2)

        source.devices = [second]
        input = try await frame(world)
        #expect(input.getConnectedGamepad(for: 1) == nil)
        #expect(input.getConnectedGamepad(for: 2)?.isGamepadButtonPressed(.a) == true)
        #expect(!input.isActionJustReleased("Jump"))
        #expect(input.isActionPressed("Boost"))

        source.devices = []
        input = try await frame(world)
        #expect(input.isActionJustReleased("Jump"))
        #expect(input.isActionJustReleased("Boost"))

        source.devices = [first]
        input = try await frame(world)
        #expect(input.getConnectedGamepads().count == 1)
        #expect(input.isActionJustPressed("Jump"))
        #expect(!input.isActionPressed("Boost"))
    }

    @Test(arguments: [false, true])
    func replacementInSameSlotReceivesAConnectionAndFreshState(sameModel: Bool) async throws {
        let source = RecordedSource()
        let world = try world(source: source)
        source.devices = [GamepadSample(id: 3, info: GamepadInfo(name: "Original"), buttons: [.a])]
        _ = try await frame(world)

        let name = sameModel ? "Original" : "Replacement"
        let generation: UInt64 = sameModel ? 1 : 0
        source.devices = [GamepadSample(id: 3, info: GamepadInfo(name: name), generation: generation, buttons: [.a])]
        let input = try await frame(world)
        let connections = input.getInputEvents().compactMap { $0 as? GamepadConnectionEvent }
        #expect(connections.map(\.isConnected) == [false, true])
        #expect(input.getConnectedGamepad(for: 3)?.info?.name == name)
        #expect(input.isActionJustReleased("Jump"))
        #expect(input.isActionJustPressed("Jump"))
        #expect(input.isActionPressed("Jump"))
    }

    @Test(arguments: [false, true])
    func replacementInSameSlotDiscardsFormerDeviceTransitions(sameModel: Bool) async throws {
        let source = RecordedSource()
        let world = try world(source: source)
        let original = GamepadSample(id: 3, info: GamepadInfo(name: "Pad"))
        source.devices = [original]
        _ = try await frame(world)

        var stalePress = original
        stalePress.buttons.insert(.a)
        let name = sameModel ? original.info.name : "Replacement"
        let generation: UInt64 = sameModel ? 1 : 0
        let replacement = GamepadSample(id: original.id, info: GamepadInfo(name: name), generation: generation)
        var replacementPress = replacement
        replacementPress.buttons.insert(.leftTriggerButton)
        source.devices = [replacement]
        source.pending = [stalePress, replacementPress, replacement]

        let input = try await frame(world)
        #expect(!input.isActionJustPressed("Jump"))
        #expect(!input.isActionJustReleased("Jump"))
        #expect(input.isActionJustPressed("Boost"))
        #expect(input.isActionJustReleased("Boost"))
    }

    @Test func buttonTapBetweenSamplesRetainsBothObservedEdges() async throws {
        let source = RecordedSource()
        let world = try world(source: source)
        let device = GamepadSample(id: 1, info: GamepadInfo(name: "Android pad"))
        var pressed = device
        pressed.buttons.insert(.a)
        source.devices = [device]
        source.pending = [pressed, device]
        let input = try await frame(world)
        #expect(input.isActionJustPressed("Jump"))
        #expect(input.isActionJustReleased("Jump"))
        #expect(!input.isActionPressed("Jump"))

        let resource = world.getRefResource(Input.self)
        resource.wrappedValue.setGameplayInputEnabled(false)
        source.pending = [pressed, device]
        resource.wrappedValue.setGameplayInputEnabled(true)
        let resumed = try await frame(world)
        #expect(!resumed.isActionJustPressed("Jump"))
        #expect(!resumed.isActionJustReleased("Jump"))
    }

    @Test func gameplayGateResamplesHeldControlsWithoutReplayingStaleInput() async throws {
        let source = RecordedSource()
        let world = try world(source: source)
        let resource = world.getRefResource(Input.self)
        source.devices = [GamepadSample(id: 1, info: GamepadInfo(name: "Pad", type: nil), buttons: [.a])]
        var input = try await frame(world)
        #expect(input.isActionPressed("Jump"))

        resource.wrappedValue.setGameplayInputEnabled(false)
        resource.wrappedValue.setGameplayInputEnabled(true)
        input = try await frame(world)
        #expect(input.isActionPressed("Jump"))

        resource.wrappedValue.setGameplayInputEnabled(false)
        source.devices = [GamepadSample(id: 2, info: GamepadInfo(name: "New pad", type: nil), buttons: [.a])]
        input = try await frame(world)
        #expect(!input.isActionPressed("Jump"))
        #expect(input.getConnectedGamepad(for: 1) == nil)
        #expect(input.getConnectedGamepad(for: 2) != nil)

        source.devices[0].buttons.removeAll()
        resource.wrappedValue.setGameplayInputEnabled(true)
        input = try await frame(world)
        #expect(!input.isActionPressed("Jump"))
        #expect(!input.isActionJustPressed("Jump"))
    }
}
