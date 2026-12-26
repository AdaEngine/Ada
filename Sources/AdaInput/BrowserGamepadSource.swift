#if os(WASI) && canImport(JavaScriptKit)
import JavaScriptKit

@MainActor
final class BrowserGamepadSource: PlatformGamepadSource {
    // Standard gamepad layout from the W3C Gamepad specification.
    private static let buttons: [GamepadButton] = [
        .a, .b, .x, .y, .leftShoulder, .rightShoulder, .leftTriggerButton, .rightTriggerButton,
        .select, .start, .leftStickButton, .rightStickButton, .dPadUp, .dPadDown, .dPadLeft, .dPadRight
    ]
    private static let axes: [GamepadAxis] = [.leftStickX, .leftStickY, .rightStickX, .rightStickY]

    private var generations: [Int: UInt64] = [:]
    private var disconnectListener: JSClosure?
    private var window: JSObject?

    init() {
        guard let window = JSObject.global.window.object,
              let addListener: ((any ConvertibleToJSValue...) -> JSValue) = window.addEventListener else { return }
        let listener = JSClosure { [weak self] arguments in
            guard let gamepad = arguments.first?.object?.gamepad.object,
                  let id = gamepad.index.number.flatMap(Int.init(exactly:)) else { return .undefined }
            MainActor.assumeIsolated {
                self?.generations[id, default: 0] &+= 1
            }
            return .undefined
        }
        _ = addListener("gamepaddisconnected", listener)
        self.window = window
        self.disconnectListener = listener
    }

    isolated deinit {
        if let window, let disconnectListener,
           let removeListener: ((any ConvertibleToJSValue...) -> JSValue) = window.removeEventListener {
            _ = removeListener("gamepaddisconnected", disconnectListener)
            disconnectListener.release()
        }
    }

    func samples() -> [GamepadSample] {
        guard let navigator = JSObject.global.navigator.object,
              let getGamepads = navigator["getGamepads"].function,
              let gamepads = (try? getGamepads.throws(this: navigator))?.object,
              let length = gamepads.length.number.flatMap(Int.init(exactly:)), length >= 0 else {
            return []
        }
        var result: [GamepadSample] = []
        for slot in 0..<length {
            guard let gamepad = gamepads[slot].object, gamepad.mapping.string == "standard",
                  gamepad.connected.boolean == true else { continue }
            let name = gamepad.id.string ?? "Browser Gamepad"
            var sample = GamepadSample(id: slot, info: GamepadInfo(name: name), generation: generations[slot] ?? 0)
            if let buttons = gamepad.buttons.object {
                for (index, control) in Self.buttons.enumerated() {
                    guard let button = buttons[index].object else { continue }
                    let value = normalized(button.value.number, minimum: 0)
                    if button.pressed.boolean ?? (value >= 0.5) { sample.buttons.insert(control) }
                    switch control {
                    case .leftTriggerButton: sample.axes[.leftTrigger] = value
                    case .rightTriggerButton: sample.axes[.rightTrigger] = value
                    default: break
                    }
                }
            }
            if let axes = gamepad.axes.object {
                for (index, axis) in Self.axes.enumerated() {
                    let value = normalized(axes[index].number, minimum: -1)
                    sample.axes[axis] = index.isMultiple(of: 2) ? value : -value
                }
            }
            result.append(sample)
        }
        return result
    }

    private func normalized(_ value: Double?, minimum: Double) -> Float {
        guard let value, value.isFinite else {
            return 0
        }
        return Float(min(1, max(minimum, value)))
    }
}
#endif
