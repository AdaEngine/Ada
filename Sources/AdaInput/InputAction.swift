import AdaUtils
import Foundation

/// One named gameplay action. Any binding may activate it; the strongest binding wins.
public struct InputAction: Codable, Equatable, Sendable {
    public var name: String
    public var bindings: [InputBinding]
    /// Analog values at or below this threshold are ignored. Must be in 0..<1.
    public var deadZone: Float

    public init(name: String, bindings: [InputBinding] = [], deadZone: Float = 0.2) {
        self.name = name
        self.bindings = bindings
        self.deadZone = deadZone
    }

    /// Validates names, duplicate bindings and analog thresholds before installing or saving a map.
    public static func validate(_ actions: [Self]) throws {
        var names = Set<String>()
        for action in actions {
            guard
                !action.name.isEmpty,
                action.name == action.name.trimmingCharacters(in: .whitespacesAndNewlines),
                !action.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else {
                throw InputActionError.invalid("Action names must be nonempty and have no surrounding whitespace or control characters.")
            }
            guard names.insert(action.name).inserted else {
                throw InputActionError.invalid("Action '\(action.name)' already exists.")
            }
            guard action.deadZone.isFinite, (0..<1).contains(action.deadZone) else {
                throw InputActionError.invalid("Dead zone for '\(action.name)' must be between 0 and 1 (exclusive).")
            }
            guard Set(action.bindings).count == action.bindings.count else {
                throw InputActionError.invalid("Action '\(action.name)' contains duplicate bindings.")
            }
            for binding in action.bindings {
                switch binding {
                case .key(.none),
                    .mouseButton(.none),
                    .mouseButton(.scrollWheel),
                    .gamepadButton(.unknown),
                    .gamepadAxis(.unknown, _):
                    throw InputActionError.invalid("Action '\(action.name)' contains an unsupported input.")
                default: break
                }
            }
        }
    }
}

public enum InputActionError: Error, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case let .invalid(message): message
        }
    }
}

/// A physical source for a gameplay action. Gamepad bindings match any connected controller.
public enum InputBinding: Codable, Hashable, Sendable {
    case key(KeyCode)
    case mouseButton(MouseButton)
    /// Vertical wheel input, active for the frame in which scrolling occurred.
    case mouseScroll(InputAxisDirection)
    case mouseMotion
    case gamepadButton(GamepadButton)
    case gamepadAxis(GamepadAxis, InputAxisDirection)
    /// Held while at least one finger is touching the screen.
    case touch
    /// A one-frame pulse for a touch lifecycle event.
    case touchEvent(InputTouchPhase)
}

public enum InputAxisDirection: String, Codable, CaseIterable, Sendable {
    case negative
    case positive

    func strength(_ sample: Float, deadZone: Float) -> Float {
        let value = self == .positive ? sample : -sample
        guard value.isFinite, value > deadZone else {
            return 0
        }
        return min(1, (value - deadZone) / (1 - deadZone))
    }
}

public enum InputTouchPhase: String, Codable, CaseIterable, Sendable {
    case began
    case moved
    case ended
    case cancelled
}

extension Input {
    /// Replaces the action map and clears action transitions. Raw device state is preserved.
    public mutating func setInputActions(_ actions: [InputAction]) throws {
        try InputAction.validate(actions)
        actionDefinitions = actions
        actionStrengths.removeAll(keepingCapacity: true)
        justPressedActions.removeAll(keepingCapacity: true)
        justReleasedActions.removeAll(keepingCapacity: true)
    }

    /// True while at least one binding is active. Unknown names return false.
    public func isActionPressed(_ name: String) -> Bool { getActionStrength(name) > 0 }
    /// True if the action became active during this frame, including a completed short tap.
    public func isActionJustPressed(_ name: String) -> Bool { justPressedActions.contains(name) }
    /// True if the last active binding was released during this frame.
    public func isActionJustReleased(_ name: String) -> Bool { justReleasedActions.contains(name) }

    /// Returns 0...1 after the dead zone. Unknown actions return zero.
    public func getActionStrength(_ name: String) -> Float { actionStrengths[name, default: 0] }

    mutating func beginActionFrame() {
        justPressedActions.removeAll(keepingCapacity: true)
        justReleasedActions.removeAll(keepingCapacity: true)
        actionScrollDirections.removeAll(keepingCapacity: true)
        actionMouseMoved = false
        actionTouchPhases.removeAll(keepingCapacity: true)
        updateActionStates()
    }

    // Called after each event to preserve press + release transitions within a single frame.
    mutating func updateActionStates() {
        for action in actionDefinitions {
            var strength: Float = 0
            for binding in action.bindings {
                strength = max(strength, bindingStrength(binding, deadZone: action.deadZone))
            }
            let wasPressed = actionStrengths[action.name, default: 0] > 0
            if !wasPressed, strength > 0 {
                justPressedActions.insert(action.name)
            }
            if wasPressed, strength == 0 {
                justReleasedActions.insert(action.name)
            }
            actionStrengths[action.name] = strength
        }
    }

    /// Remove UI-owned input from gameplay while preserving the raw events for UI dispatch.
    /// A nil window routes the whole input pool to a single surface.
    package mutating func consumeUIActions(modal: Bool, textInput: Bool, focusedButton: Bool, window: RID? = nil) {
        if modal {
            for event in eventsPool where window == nil || event.window == window {
                guard (event as? MouseEvent)?.button == .scrollWheel else { continue }
                blockScenePicking(for: event)
            }
        }
        guard !actionDefinitions.isEmpty else {
            return
        }
        let capturedMouse = mouseEvents.values.contains { event in
            isScenePickingBlocked(eventID: event.id) || isScenePickingBlocked(pointer: .mouse(window: event.window))
        }
        let capturedTouch = touches.contains {
            isScenePickingBlocked(pointer: .touch(window: $0.window, contact: $0.contactID))
        }
        let touchPointerCaptured = mapsTouchToMouse && (capturedTouch || eventsPool.contains { $0 is TouchEvent && isScenePickingBlocked(eventID: $0.id) })
        let routed = eventsPool.contains { isScenePickingBlocked(eventID: $0.id) }
        guard modal || textInput || focusedButton || capturedMouse || capturedTouch || routed else {
            return
        }
        for action in actionDefinitions {
            var affected = false
            var remaining: Float = 0
            var independentTransition = false
            // A release-only frame must retain the end of a previously held independent source.
            let releaseOnly = justReleasedActions.contains(action.name) && !justPressedActions.contains(action.name)
            for binding in action.bindings {
                let blocked: Bool
                switch binding {
                case let .key(key):
                    blocked = textInput || (focusedButton && (key == .enter || key == .space || key == .tab))
                case let .mouseButton(button):
                    blocked = touchPointerCaptured || mouseEvents[button].map {
                        isScenePickingBlocked(eventID: $0.id) || isScenePickingBlocked(pointer: .mouse(window: $0.window))
                    } == true || eventsPool.contains { ($0 as? MouseEvent)?.button == button && isScenePickingBlocked(eventID: $0.id) }
                case .mouseMotion, .mouseScroll:
                    blocked = touchPointerCaptured || capturedMouse || eventsPool.contains { $0 is MouseEvent && isScenePickingBlocked(eventID: $0.id) }
                case .touch:
                    blocked = !touches.contains {
                        !isScenePickingBlocked(pointer: .touch(window: $0.window, contact: $0.contactID)) && !isScenePickingBlocked(eventID: $0.id)
                    } && (capturedTouch || eventsPool.contains { $0 is TouchEvent && isScenePickingBlocked(eventID: $0.id) })
                case let .touchEvent(phase):
                    blocked = eventsPool.contains { event in
                        guard let touch = event as? TouchEvent, isScenePickingBlocked(eventID: event.id) else {
                            return false
                        }
                        switch (touch.phase, phase) {
                        case (.began, .began), (.moved, .moved), (.ended, .ended), (.cancelled, .cancelled): return true
                        default: return false
                        }
                    }
                case .gamepadButton, .gamepadAxis: blocked = false
                }
                if modal || blocked {
                    affected = true
                } else {
                    remaining = max(remaining, bindingStrength(binding, deadZone: action.deadZone))
                    if !justPressedActions.isEmpty || !justReleasedActions.isEmpty {
                        independentTransition = independentTransition || hasTransition(for: binding, deadZone: action.deadZone, releaseOnly: releaseOnly)
                    }
                }
            }
            guard affected else { continue }
            actionStrengths[action.name] = min(remaining, getActionStrength(action.name))
            if remaining == 0, !independentTransition {
                justPressedActions.remove(action.name)
                justReleasedActions.remove(action.name)
            }
        }
    }

    /// A complete press and release of another source may have ended before UI routing runs.
    private func hasTransition(for binding: InputBinding, deadZone: Float, releaseOnly: Bool) -> Bool {
        eventsPool.contains { event in
            guard !isScenePickingBlocked(eventID: event.id) else {
                return false
            }
            switch binding {
            case let .key(key):
                guard let keyEvent = event as? KeyEvent else {
                    return false
                }
                return keyEvent.keyCode == key && keyEvent.status == (releaseOnly ? .up : .down) && !keyEvent.isRepeated
            case let .gamepadButton(button):
                guard let press = event as? GamepadButtonEvent else {
                    return false
                }
                return press.button == button && press.isPressed != releaseOnly
            case let .gamepadAxis(axis, direction):
                guard let motion = event as? GamepadAxisEvent, motion.axis == axis else {
                    return false
                }
                return (direction.strength(motion.value, deadZone: deadZone) > 0) != releaseOnly
            case let .mouseButton(button):
                guard let mouse = event as? MouseEvent else {
                    return false
                }
                return mouse.button == button && mouse.phase == (releaseOnly ? .ended : .began)
            case .mouseMotion: return (event as? MouseEvent)?.phase == .changed
            case .mouseScroll: return (event as? MouseEvent)?.button == .scrollWheel
            case .touch: return (event as? TouchEvent)?.phase == (releaseOnly ? .ended : .began)
            case .touchEvent: return false
            }
        }
    }

    private func bindingStrength(_ binding: InputBinding, deadZone: Float) -> Float {
        switch binding {
        case let .key(key): return isKeyPressed(key) ? 1 : 0
        case let .mouseButton(button): return isMouseButtonPressed(button) ? 1 : 0
        case let .mouseScroll(direction): return actionScrollDirections.contains(direction) ? 1 : 0
        case .mouseMotion: return actionMouseMoved ? 1 : 0
        case .touch: return touches.isEmpty ? 0 : 1
        case let .touchEvent(phase): return actionTouchPhases.contains(phase) ? 1 : 0
        case let .gamepadButton(button):
            return gamepads.values.contains { $0.isGamepadButtonPressed(button) } ? 1 : 0
        case let .gamepadAxis(axis, direction):
            var strength: Float = 0
            for gamepad in gamepads.values {
                strength = max(strength, direction.strength(gamepad.getAxisValue(axis), deadZone: deadZone))
            }
            return strength
        }
    }
}
