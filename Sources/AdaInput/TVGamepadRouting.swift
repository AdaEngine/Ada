#if os(tvOS)
import GameController

/// Coordinates a native tvOS focus surface with the game's Game Controller event stream.
@_spi(AdaEngine) @MainActor
public enum TVGamepadRouting {
    public static var menuAction: (() -> Void)?
    private static var capturing: Bool?
    private static var held: Set<ObjectIdentifier> = []
    private static var menuPresses: Set<ObjectIdentifier> = []

    public static func setCapturing(_ enabled: Bool) {
        guard capturing != enabled else {
            return
        }
        capturing = enabled
        held.removeAll(keepingCapacity: true)
        menuPresses.removeAll(keepingCapacity: true)
        guard enabled else {
            return
        }
        for controller in GCController.controllers() {
            let profile = controller.physicalInputProfile
            for button in profile.allButtons where button.isPressed || button.value > 0.1 {
                held.insert(ObjectIdentifier(button))
            }
            for axis in profile.allAxes where abs(axis.value) > 0.1 {
                held.insert(ObjectIdentifier(axis))
            }
            for pad in profile.allDpads {
                for button in [pad.up, pad.down, pad.left, pad.right] where button.isPressed {
                    held.insert(ObjectIdentifier(button))
                }
            }
        }
    }

    static func accepts(_ id: ObjectIdentifier, active: Bool) -> Bool {
        guard capturing != false else {
            return false
        }
        guard held.contains(id) else {
            return true
        }
        if !active { held.remove(id) }
        return false
    }

    static func acceptsRemoteMenu(_ id: ObjectIdentifier, pressed: Bool) -> Bool {
        guard accepts(id, active: pressed) else {
            return false
        }
        guard let menuAction else {
            return true
        }
        if pressed {
            menuPresses.insert(id)
        } else if menuPresses.remove(id) != nil {
            menuAction()
        }
        return false
    }
}
#endif
