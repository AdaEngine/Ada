import AdaUtils

struct GamepadSample {
    struct Connection: Equatable {
        let info: GamepadInfo
        let generation: UInt64
    }

    let id: Int
    let info: GamepadInfo
    var generation: UInt64 = 0
    var buttons: Set<GamepadButton> = []
    var axes: [GamepadAxis: Float] = [:]

    var connection: Connection { Connection(info: info, generation: generation) }
}

@MainActor
protocol PlatformGamepadSource: AnyObject {
    func samples() -> [GamepadSample]

    /// Changes observed by an event-based source between two input frames.
    func transitions() -> [GamepadSample]

    /// Drops intermediate events when gameplay changes between active and suspended.
    func discardTransitions()
}

extension PlatformGamepadSource {
    func transitions() -> [GamepadSample] { [] }
    func discardTransitions() {}
}

/// Owns the samples delivered to one game world and shares the normal Input event path.
@MainActor
final class PlatformGamepadInput {
    private var source: (any PlatformGamepadSource)?
    private var connected: [Int: GamepadSample.Connection] = [:]
    private var delivered: [Int: GamepadSample] = [:]

    init(source: any PlatformGamepadSource) {
        self.source = source
    }

    static func makeDefault() -> PlatformGamepadInput? {
        #if os(Windows) || os(Linux) || os(Android)
            PlatformGamepadInput(source: NativeGamepadSource())
        #elseif os(WASI) && canImport(JavaScriptKit)
            PlatformGamepadInput(source: BrowserGamepadSource())
        #else
            nil
        #endif
    }

    func stop() {
        source = nil
        connected.removeAll()
        delivered.removeAll()
    }

    func resetDeliveredControls() {
        delivered.removeAll(keepingCapacity: true)
        source?.discardTransitions()
    }

    func poll(into input: inout Input) {
        guard let source else {
            return
        }
        let samples = source.samples()
        let current = Dictionary(uniqueKeysWithValues: samples.map { ($0.id, $0.connection) })
        let time = AdaUtils.TimeInterval(Time.absolute)
        for id in connected.keys.sorted() where current[id] != connected[id] {
            input.receiveEvent(GamepadConnectionEvent(gamepadId: id, isConnected: false, gamepadInfo: nil, window: .empty, time: time))
            delivered[id] = nil
        }
        for sample in samples where connected[sample.id] != sample.connection {
            input.receiveEvent(
                GamepadConnectionEvent(gamepadId: sample.id, isConnected: true, gamepadInfo: sample.info, window: .empty, time: time)
            )
        }
        connected = current

        let transitions = source.transitions()
        guard input.isGameplayInputEnabled else {
            return
        }
        for sample in transitions where current[sample.id] == sample.connection {
            deliverControls(sample, into: &input, at: time)
        }
        for sample in samples {
            deliverControls(sample, into: &input, at: time)
        }
    }

    private func deliverControls(_ sample: GamepadSample, into input: inout Input, at time: AdaUtils.TimeInterval) {
        let previous = delivered[sample.id]
        for button in GamepadButton.allCases where button != .unknown {
            let wasPressed = previous?.buttons.contains(button) ?? false
            let pressed = sample.buttons.contains(button)
            guard wasPressed != pressed else { continue }
            let pressure: Float
            switch button {
            case .leftTriggerButton: pressure = sample.axes[.leftTrigger] ?? (pressed ? 1 : 0)
            case .rightTriggerButton: pressure = sample.axes[.rightTrigger] ?? (pressed ? 1 : 0)
            default: pressure = pressed ? 1 : 0
            }
            input.receiveEvent(
                GamepadButtonEvent(
                    gamepadId: sample.id, button: button, isPressed: pressed, pressure: pressure, window: .empty, time: time
                )
            )
        }
        for axis in GamepadAxis.allCases where axis != .unknown {
            let value = sample.axes[axis] ?? 0
            if value != (previous?.axes[axis] ?? 0) {
                input.receiveEvent(GamepadAxisEvent(gamepadId: sample.id, axis: axis, value: value, window: .empty, time: time))
            }
        }
        delivered[sample.id] = sample
    }
}
