#if (os(Windows) || os(Linux) || os(Android) || os(WASI)) && canImport(Mado)
import AdaECS
@_spi(Internal) import AdaInput
import AdaUtils
import Mado
import Math

/// Translates Mado's device and text events to Ada's existing input queues.
@MainActor
final class MadoInput {
    private struct WindowState {
        var position: Point = .zero
        var modifiers: KeyModifier = []
        var keys: Set<KeyCode> = []
        var buttons: [AdaInput.MouseButton] = []
        var contacts: [UInt64: RID] = [:]
    }

    private var states: [RID: WindowState] = [:]

    func receive(_ event: Mado.WindowEvent, window: RID, scale: Float, captured: Bool, input: Ref<Input>?) {
        guard let input else {
            return
        }
        var state = states[window] ?? WindowState()
        defer { states[window] = state }
        let time = Float(Time.absolute)

        switch event {
        case .keyboardInput(let event):
            state.modifiers = Self.modifiers(event.modifiers)
            let key = Self.keyCode(event.physicalKey)
            guard key != .none else {
                return
            }
            if event.isSynthetic && event.state == .released && !state.keys.contains(key) {
                return
            }
            if event.state == .pressed {
                state.keys.insert(key)
            } else {
                state.keys.remove(key)
            }
            input.wrappedValue.receiveEvent(AdaInput.KeyEvent(
                window: window,
                keyCode: key,
                modifiers: state.modifiers,
                status: event.state == .pressed ? .down : .up,
                time: time,
                isRepeated: event.isRepeat
            ))
        case .modifiersChanged(let modifiers):
            state.modifiers = Self.modifiers(modifiers)
        case .textInput(let text):
            if text == "\u{8}" {
                Self.text(window, text: "", action: .deleteBackward, time: time, input: input)
            } else {
                Self.text(window, text: text, action: .insert, time: time, input: input)
            }
        case .ime(let event):
            switch event {
            case .preedit(let text, _):
                Self.text(window, text: text, action: .setComposingText, time: time, input: input)
            case .commit(let text):
                Self.text(window, text: text, action: .commitText, time: time, input: input)
            case .disabled:
                Self.text(window, text: "", action: .finishComposingText, time: time, input: input)
            default:
                break
            }
        case .pointerMoved(let position):
            guard !captured else {
                return
            }
            state.position = Self.position(position, scale: scale)
            input.wrappedValue.mousePosition = state.position
            Self.mouse(window, state: state, button: state.buttons.first ?? .none, phase: .changed, time: time, input: input)
        case let .pointerButton(button, buttonState, position):
            guard let button = Self.button(button) else {
                return
            }
            if !captured { state.position = Self.position(position, scale: scale) }
            input.wrappedValue.mousePosition = state.position
            if buttonState == .pressed {
                if !state.buttons.contains(button) { state.buttons.append(button) }
            } else {
                state.buttons.removeAll { $0 == button }
            }
            Self.mouse(window, state: state, button: button, phase: buttonState == .pressed ? .began : .ended, time: time, input: input)
        case let .mouseWheel(scroll, position):
            if !captured { state.position = Self.position(position, scale: scale) }
            let delta: Point
            let precise: Bool
            switch scroll {
            case let .lines(x, y):
                delta = Point(x: Float(x), y: Float(y))
                precise = false
            case let .pixels(x, y):
                delta = Point(x: Float(x) / scale, y: Float(y) / scale)
                precise = true
            }
            var scrollEvent = AdaInput.MouseEvent(
                window: window,
                button: .scrollWheel,
                scrollDelta: delta,
                mousePosition: state.position,
                phase: .changed,
                modifierKeys: state.modifiers,
                time: time
            )
            scrollEvent.hasPreciseScrollingDeltas = precise
            input.wrappedValue.receiveEvent(scrollEvent)
        case .touch(let touch):
            let contact = state.contacts[touch.id] ?? RID()
            let phase: AdaInput.TouchEvent.Phase
            switch touch.phase {
            case .started: phase = .began
            case .moved: phase = .moved
            case .ended: phase = .ended
            case .cancelled: phase = .cancelled
            }
            state.contacts[touch.id] = phase == .ended || phase == .cancelled ? nil : contact
            input.wrappedValue.receiveEvent(AdaInput.TouchEvent(
                window: window, location: Self.position(touch.position, scale: scale), phase: phase, time: time, contactID: contact
            ))
        default:
            break
        }
    }

    func relativeMotion(_ event: Mado.DeviceEvent, window: RID, scale: Float, input: Ref<Input>?) {
        guard case let .mouseMotion(x, y) = event, let input else {
            return
        }
        let state = states[window] ?? WindowState()
        input.wrappedValue.receiveEvent(AdaInput.MouseEvent(
            window: window,
            button: state.buttons.first ?? .none,
            motionDelta: Vector2(x: Float(x) / scale, y: Float(y) / scale),
            mousePosition: state.position,
            phase: .changed,
            modifierKeys: state.modifiers,
            time: Float(Time.absolute)
        ))
    }

    func cancel(window: RID, input: Ref<Input>?) {
        guard let state = states.removeValue(forKey: window), let input else {
            return
        }
        let time = Float(Time.absolute)
        for key in state.keys {
            input.wrappedValue.receiveEvent(AdaInput.KeyEvent(
                window: window, keyCode: key, modifiers: [], status: .up, time: time, isRepeated: false
            ))
        }
        Self.cancelButtons(window: window, state: state, time: time, input: input)
        for contact in state.contacts.values {
            input.wrappedValue.receiveEvent(AdaInput.TouchEvent(
                window: window, location: state.position, phase: .cancelled, time: time, contactID: contact
            ))
        }
    }

    func cancelPointer(window: RID, input: Ref<Input>?) {
        guard var state = states[window] else {
            return
        }
        if let input { Self.cancelButtons(window: window, state: state, time: Float(Time.absolute), input: input) }
        state.buttons.removeAll()
        states[window] = state
    }

    private static func cancelButtons(window: RID, state: WindowState, time: AdaUtils.TimeInterval, input: Ref<Input>) {
        for button in state.buttons {
            Self.mouse(window, state: state, button: button, phase: .cancelled, time: time, input: input)
        }
    }

    static func cursor(_ shape: Input.CursorShape) -> CursorIcon {
        switch shape {
        case .arrow, .help: .arrow
        case .iBeam: .text
        case .wait, .busy: .wait
        case .cross: .crosshair
        case .pointingHand: .pointingHand
        case .drag, .drop, .move: .move
        case .forbidden: .notAllowed
        case .resizeLeft, .resizeRight, .resizeLeftRight: .resizeHorizontal
        case .resizeUp, .resizeDown, .resizeUpDown: .resizeVertical
        }
    }

    private static func position(_ position: PhysicalPosition, scale: Float) -> Point {
        Point(x: Float(position.x) / scale, y: Float(position.y) / scale)
    }

    private static func modifiers(_ incoming: Modifiers) -> KeyModifier {
        var result: KeyModifier = []
        if incoming.contains(.capsLock) { result.insert(.capsLock) }
        if incoming.contains(.shift) { result.insert(.shift) }
        if incoming.contains(.control) { result.insert(.control) }
        if incoming.contains(.alt) { result.insert(.alt) }
        if incoming.contains(.system) { result.insert(.main) }
        return result
    }

    private static func keyCode(_ physical: PhysicalKey) -> KeyCode {
        guard case .code(let code) = physical else {
            return .none
        }
        switch code {
        case "Enter", "NumpadEnter": return .enter
        case "Space": return .space
        case "Escape": return .escape
        case "Backspace": return .backspace
        case "Tab": return .tab
        case "ArrowLeft": return .arrowLeft
        case "ArrowRight": return .arrowRight
        case "ArrowUp": return .arrowUp
        case "ArrowDown": return .arrowDown
        case "ShiftLeft", "ShiftRight": return .shift
        case "ControlLeft", "ControlRight": return .ctrl
        case "AltLeft", "AltRight": return .alt
        case "MetaLeft", "MetaRight": return .meta
        case "CapsLock": return .capslock
        case "Semicolon": return .semicolon
        case "Equal", "NumpadEqual": return .equals
        case "Comma": return .comma
        case "Minus", "NumpadSubtract": return .minus
        case "Period", "NumpadDecimal": return .period
        case "Slash", "NumpadDivide": return .slash
        case "NumpadAdd": return .plus
        case "NumpadMultiply": return .asterisk
        case "Backquote": return .backquote
        case "BracketLeft": return .leftBracket
        case "BracketRight": return .rightBracket
        case "Backslash", "IntlBackslash": return .backslash
        case "Quote": return .quote
        case "AudioVolumeMute": return .volumeMute
        case "AudioVolumeDown": return .volumeDown
        case "AudioVolumeUp": return .volumeUp
        default:
            if code.hasPrefix("Key") && code.count == 4 {
                return KeyCode(rawValue: code.suffix(1).lowercased()) ?? .none
            }
            if (code.hasPrefix("Digit") || code.hasPrefix("Numpad")), let digit = code.last, digit.isASCII && digit.isNumber {
                return KeyCode(rawValue: code.suffix(1).lowercased()) ?? .none
            }
            return KeyCode(rawValue: code) ?? KeyCode(rawValue: code.prefix(1).lowercased() + code.dropFirst()) ?? .none
        }
    }

    private static func button(_ incoming: Mado.MouseButton) -> AdaInput.MouseButton? {
        switch incoming {
        case .left: .left
        case .right: .right
        case .middle: .middle
        default: nil
        }
    }

    private static func mouse(
        _ window: RID,
        state: WindowState,
        button: AdaInput.MouseButton,
        phase: AdaInput.MouseEvent.Phase,
        time: AdaUtils.TimeInterval,
        input: Ref<Input>
    ) {
        input.wrappedValue.receiveEvent(AdaInput.MouseEvent(
            window: window, button: button, mousePosition: state.position, phase: phase, modifierKeys: state.modifiers, time: time
        ))
    }

    private static func text(
        _ window: RID, text: String, action: TextInputEvent.Action, time: AdaUtils.TimeInterval, input: Ref<Input>
    ) {
        input.wrappedValue.receiveEvent(TextInputEvent(window: window, text: text, action: action, time: time))
    }
}
#endif
