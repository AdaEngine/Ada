import AdaEngine
#if !os(WASI)
import COpenXR

typealias XRControllerSample = AXHand
#endif

struct GripLatch {
    private enum State { case waitingForRelease, ready, held }
    private var state = State.waitingForRelease

    mutating func update(valid: Bool, squeeze: Float) -> Bool {
        if !valid || !squeeze.isFinite {
            state = .waitingForRelease
        } else if squeeze <= 0.4 {
            state = .ready
        } else if state == .ready && squeeze > 0.65 {
            state = .held
        }
        return state == .held
    }
}

public struct OpenXRController: Sendable {
    public let grip: Transform3D?
    public let aim: Transform3D?
    public let velocity: Vector3?
    public let trigger: Float?
    public let squeeze: Float?
    public let stick: Vector2?
    public let click: Bool?
    public let primary: Bool?
    public let secondary: Bool?
    public let grabbing: Bool

    init() {
        var latch = GripLatch()
        self.init(XRControllerSample(), origin: .identity, latch: &latch)
    }

    init(_ raw: XRControllerSample, origin: Transform3D, latch: inout GripLatch) {
        grip = raw.gripValid ? origin * raw.grip.transform : nil
        aim = raw.aimValid ? origin * raw.aim.transform : nil
        let v = raw.velocity
        velocity = raw.gripValid && raw.velocityValid && !raw.reset ? (origin * Vector4(v.x, v.y, -v.z, 0)).xyz : nil
        trigger = raw.active & 4 != 0 ? raw.trigger : nil
        squeeze = raw.active & 8 != 0 ? raw.squeeze : nil
        stick = raw.active & 16 != 0 ? Vector2(raw.stickX, raw.stickY) : nil
        click = raw.active & 32 != 0 ? raw.click : nil
        primary = raw.active & 64 != 0 ? raw.primary : nil
        secondary = raw.active & 128 != 0 ? raw.secondary : nil
        grabbing = latch.update(valid: raw.gripValid && squeeze != nil, squeeze: raw.squeeze)
    }
}

/// Snapshot for one focused frame. An inactive action has no value.
public struct OpenXRInput: Resource {
    public let left: OpenXRController
    public let right: OpenXRController
    public internal(set) var leftInteractor: OpenXRInteractor
    public internal(set) var rightInteractor: OpenXRInteractor
    public let head: Transform3D
    public let floorBased: Bool
    /// Height of the tracked floor in the current room coordinate system.
    public internal(set) var floorY: Float = 0
    public let delta: Float
    public let reset: Bool

    var grips: [SpatialGrip] {
        var contacts: [SpatialGrip] = []
        if let left = leftInteractor.selection { contacts.append(left) }
        if let right = rightInteractor.selection { contacts.append(right) }
        return contacts
    }

    var panelInput: SpatialInput {
        var input = SpatialInput(grips: grips)
        if let end = leftInteractor.selectionEnd { input.transitions.append((end, .ended)) }
        if let end = rightInteractor.selectionEnd { input.transitions.append((end, .ended)) }
        return input
    }
}

/// Keep a simultaneous squeeze out of gameplay until the player releases it,
/// even if the UI disappears or the trigger is released first.
struct XRPanelRouting {
    private var blocked = Set<SpatialInteractor>()

    mutating func gameplay(_ input: inout OpenXRInput, remaining: SpatialInput) -> SpatialInput {
        var result = SpatialInput()
        route(&input.leftInteractor, side: .leftHand, remaining: remaining, into: &result)
        route(&input.rightInteractor, side: .rightHand, remaining: remaining, into: &result)
        return result
    }

    private mutating func route(
        _ source: inout OpenXRInteractor, side: SpatialInteractor, remaining: SpatialInput, into result: inout SpatialInput
    ) {
        if source.selection != nil && !remaining.grips.contains(where: { $0.interactor == side }) {
            blocked.insert(side)
        }
        if blocked.contains(side) {
            if source.grip == nil && source.selection == nil { blocked.remove(side) }
            source.grip = nil
            source.grab = nil
            source.releaseVelocity = nil
        } else if let pose = source.grip {
            result.grips.append(SpatialGrip(interactor: side, pose: pose))
        }
    }
}
