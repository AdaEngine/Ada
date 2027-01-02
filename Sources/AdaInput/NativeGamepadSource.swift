#if os(Windows) || os(Linux) || os(Android)
#if os(Android)
import CAndroid
#endif
import CGamepad
import Foundation

@safe
@MainActor
final class NativeGamepadSource: PlatformGamepadSource {
    #if os(Android)
        private var cursor = unsafe ada_android_gamepads_sequence()
        private var pending = [AdaNativeGamepadState](repeating: AdaNativeGamepadState(), count: Int(ADA_ANDROID_GAMEPAD_TRANSITION_CAPACITY))
    #else
        private let reader = unsafe ada_gamepad_create()

        isolated deinit {
            unsafe ada_gamepad_destroy(reader)
        }
    #endif

    private var states = [AdaNativeGamepadState](repeating: AdaNativeGamepadState(), count: Int(ADA_GAMEPAD_MAX_COUNT))
    private static let buttonMap: [(AdaGamepadButton, GamepadButton)] = [
        (ADA_GAMEPAD_A, .a), (ADA_GAMEPAD_B, .b), (ADA_GAMEPAD_X, .x), (ADA_GAMEPAD_Y, .y),
        (ADA_GAMEPAD_LEFT_SHOULDER, .leftShoulder), (ADA_GAMEPAD_RIGHT_SHOULDER, .rightShoulder),
        (ADA_GAMEPAD_LEFT_TRIGGER, .leftTriggerButton), (ADA_GAMEPAD_RIGHT_TRIGGER, .rightTriggerButton),
        (ADA_GAMEPAD_LEFT_STICK, .leftStickButton), (ADA_GAMEPAD_RIGHT_STICK, .rightStickButton),
        (ADA_GAMEPAD_UP, .dPadUp), (ADA_GAMEPAD_DOWN, .dPadDown), (ADA_GAMEPAD_LEFT, .dPadLeft), (ADA_GAMEPAD_RIGHT, .dPadRight),
        (ADA_GAMEPAD_START, .start), (ADA_GAMEPAD_SELECT, .select)
    ]

    func samples() -> [GamepadSample] {
        let count = unsafe states.withUnsafeMutableBufferPointer { states in
            #if os(Android)
                unsafe ada_android_gamepads_poll(states.baseAddress, states.count)
            #else
                unsafe ada_gamepad_poll(reader, states.baseAddress, states.count)
            #endif
        }
        return states.prefix(count).map { Self.sample($0) }
    }

    #if os(Android)
        func transitions() -> [GamepadSample] {
            let count = pending.withUnsafeMutableBufferPointer { states in
                unsafe ada_android_gamepads_transitions(&cursor, states.baseAddress, states.count)
            }
            return pending.prefix(count).map { Self.sample($0) }
        }

        func discardTransitions() {
            cursor = unsafe ada_android_gamepads_sequence()
        }
    #endif

    private static func sample(_ state: AdaNativeGamepadState) -> GamepadSample {
        let name = unsafe withUnsafeBytes(of: state.name) { bytes in
            unsafe String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? "Gamepad"
        }
        var sample = GamepadSample(id: Int(state.id), info: GamepadInfo(name: name))
        for (nativeButton, button) in Self.buttonMap where state.buttons & UInt32(nativeButton.rawValue) != 0 {
            sample.buttons.insert(button)
        }
        sample.axes = [
            .leftStickX: state.left_x, .leftStickY: state.left_y,
            .rightStickX: state.right_x, .rightStickY: state.right_y,
            .leftTrigger: state.left_trigger, .rightTrigger: state.right_trigger
        ]
        return sample
    }
}
#endif
