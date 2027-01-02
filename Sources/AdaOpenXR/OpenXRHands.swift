import AdaEngine
#if !os(WASI)
import COpenXR
#endif

/// OpenXR joint order. Missing samples occupy their original slots.
public enum OpenXRJoint: Int, CaseIterable, Sendable {
    case palm, wrist, thumbMetacarpal, thumbProximal, thumbDistal, thumbTip
    case indexMetacarpal, indexProximal, indexIntermediate, indexDistal, indexTip
    case middleMetacarpal, middleProximal, middleIntermediate, middleDistal, middleTip
    case ringMetacarpal, ringProximal, ringIntermediate, ringDistal, ringTip
    case littleMetacarpal, littleProximal, littleIntermediate, littleDistal, littleTip
}

public struct OpenXRJointSample: Sendable {
    public let pose: Transform3D
    public let radius: Float?
}

public enum OpenXRSource: Sendable { case unavailable, controller, hand }
public enum OpenXRGrab: Sendable { case squeeze, pinch, fist }

public struct OpenXRHand: Sendable {
    public let joints: [OpenXRJointSample?]
    public let palm: SpatialHandPose
    public let isPointing: Bool
    public let isFist: Bool
    public let isPinching: Bool
    public let pinchStrength: Float?

    public subscript(_ joint: OpenXRJoint) -> OpenXRJointSample? { joints[joint.rawValue] }

    #if !os(WASI)
    static func samples(_ skeleton: borrowing AXSkeleton, origin: Transform3D) -> [OpenXRJointSample?] {
        unsafe withUnsafePointer(to: skeleton) { pointer in
            guard unsafe ax_joint(pointer, 0).valid else {
                return []
            }
            return OpenXRJoint.allCases.map { joint in
                let raw = unsafe ax_joint(pointer, UInt32(joint.rawValue))
                return raw.valid ? OpenXRJointSample(pose: origin * raw.pose.transform, radius: raw.radius > 0 ? raw.radius : nil) : nil
            }
        }
    }
    #endif
}

/// A single side's chosen source. A cancelled grab never produces release velocity.
public struct OpenXRInteractor: Sendable {
    public var source: OpenXRSource = .unavailable
    public var hand: OpenXRHand?
    public var grab: OpenXRGrab?
    public var grip: Transform3D?
    public var releaseVelocity: Vector3?
    var selection: SpatialGrip?
    var selectionEnd: SpatialGrip?
}

struct XRInteractionState {
    private var pinch = SpatialPinchState()
    private var trigger = GripLatch()
    private var selecting = false
    private var armed = false
    private var fist = false
    private var grab: OpenXRGrab?
    private var motion: (position: Vector3, time: Int64)?
    private var controllerAnchor: Vector3?
    private var lastControllerUse: Int64?
    private var lastHandUse: Int64?
    private var latch = GripLatch()
    private(set) var source: OpenXRSource = .unavailable
    private(set) var controller = OpenXRController()

    private mutating func choose(_ raw: XRControllerSample, hand: Bool, time: Int64) -> OpenXRSource {
        guard raw.gripValid else {
            controllerAnchor = nil
            lastControllerUse = nil
            return hand ? .hand : .unavailable
        }
        let position = raw.grip.transform.origin
        let moved = controllerAnchor.map { ($0 - position).length > 0.015 } ?? false
        let active = raw.squeeze > 0.1 || raw.trigger > 0.1 || raw.click || raw.primary || raw.secondary
            || abs(raw.stickX) > 0.2 || abs(raw.stickY) > 0.2
        if active || moved || controllerAnchor == nil {
            controllerAnchor = position
            if active || moved || source != .hand { lastControllerUse = time }
        }
        if active || moved || (lastControllerUse.map { time - $0 < 350_000_000 } ?? false) {
            return .controller
        }
        if hand {
            return .hand
        }
        // Cancel immediately, but do not flash an idle controller for a single missed palm sample.
        if let lastHandUse, time - lastHandUse < 180_000_000 {
            return .unavailable
        }
        return .controller
    }

    mutating func update(
        _ raw: XRControllerSample, joints: [OpenXRJointSample?], side: SpatialInteractor, time: Int64, origin: Transform3D = .identity
    ) -> OpenXRInteractor {
        let hasPalm = joints.count == OpenXRJoint.allCases.count && joints[0] != nil
        let next = choose(raw, hand: hasPalm, time: time)
        if next == .hand { lastHandUse = time }
        if next == .controller { lastHandUse = nil }
        if source != next || (raw.reset && next == .controller) {
            source = next
            latch = GripLatch()
            trigger = GripLatch()
            selecting = false
            pinch = SpatialPinchState()
            armed = false
            fist = false
            grab = nil
            motion = nil
        }
        controller = OpenXRController(next == .controller ? raw : XRControllerSample(), origin: origin, latch: &latch)
        var result = OpenXRInteractor(source: source)
        if next == .controller {
            let aim = controller.aim
            let pressed = trigger.update(
                valid: aim != nil && controller.trigger != nil && (selecting || grab != .squeeze),
                squeeze: controller.trigger ?? 0
            )
            if let aim, let value = controller.trigger, value.isFinite {
                let ray = Ray(origin: aim.origin, direction: aim.z.xyz.normalized)
                let pointer = SpatialGrip(interactor: side, pose: aim, ray: ray)
                if pressed { result.selection = pointer }
                if selecting && value <= 0.4 { result.selectionEnd = pointer }
            }
            selecting = pressed
            if grab == .squeeze, let squeeze = controller.squeeze, squeeze.isFinite, squeeze <= 0.4 {
                result.releaseVelocity = controller.velocity
            }
            grab = controller.grabbing ? .squeeze : nil
            result.grab = grab
            result.grip = controller.grabbing ? controller.grip : nil
        } else if next == .hand, let palm = joints[0]?.pose {
            result.hand = recognize(joints, palm: palm, side: side, time: time, result: &result)
        }
        return result
    }

    private mutating func recognize(
        _ joints: [OpenXRJointSample?], palm: Transform3D, side: SpatialInteractor, time: Int64, result: inout OpenXRInteractor
    ) -> OpenXRHand {
        func point(_ id: OpenXRJoint) -> Vector3? { joints[id.rawValue]?.pose.origin }
        let thumb = point(.thumbTip)
        let index = point(.indexTip)
        let distance = thumb.flatMap { thumb in index.map { ($0 - thumb).length } }
        let pinching = pinch.update(distance: distance, isTracked: distance != nil)
        // Normalize fingertip distance by palm size so smaller hands use the same curl thresholds.
        let span = point(.wrist).map { min(0.075, max(0.03, (palm.origin - $0).length)) }
        func reach(_ tip: OpenXRJoint) -> Float? {
            guard let span, let tip = point(tip) else {
                return nil
            }
            return (tip - palm.origin).length / span
        }
        let fingers = [reach(.indexTip), reach(.middleTip), reach(.ringTip), reach(.littleTip)].compactMap { $0 }
        let complete = fingers.count == 4
        let closedLimit: Float = fist ? 1.45 : 1.1
        fist = complete && fingers.allSatisfy { $0 < closedLimit }
        let open = complete && !pinching && fingers.allSatisfy { $0 > 1.5 }
        let pointing = complete && !pinching && fingers[0] > 1.5 && fingers.dropFirst().allSatisfy { $0 < 1.3 }
        let neutral = complete && (distance ?? 0) >= 0.04 && fingers.contains { $0 >= 1.45 }
        let lost = grab != nil && (distance == nil || !complete)
        if complete, let index, let thumb, !fist {
            var contact = palm
            contact.origin = (index + thumb) * 0.5
            let pointer = SpatialGrip(interactor: side, pose: contact)
            if pinching && (selecting || (armed && grab == nil)) { result.selection = pointer }
            if selecting && !pinching { result.selectionEnd = pointer }
        }
        selecting = result.selection != nil
        if lost {
            grab = nil
            armed = false
            motion = nil
        } else if grab != nil {
            if !pinching && !fist {
                result.releaseVelocity = velocity(at: palm.origin, time: time)
                grab = nil
                armed = false
            }
        } else if armed && complete && distance != nil {
            #if !ADA_XR_NO_HAND_GRAB
            if fist { grab = .fist } else if pinching { grab = .pinch }
            #endif
        }
        if grab == nil && !lost {
            if distance == nil || !complete { armed = false } else if neutral { armed = true }
        }
        if let grab {
            var grip = palm
            if grab == .pinch, let thumb, let index { grip.origin = (thumb + index) * 0.5 }
            result.grip = grip
            result.grab = grab
            motion = (palm.origin, time)
        } else {
            motion = nil
        }
        return OpenXRHand(
            joints: joints,
            palm: SpatialHandPose(interactor: side, pose: palm, palmNormal: -palm.y.xyz, isOpen: open),
            isPointing: pointing,
            isFist: fist,
            isPinching: pinching,
            pinchStrength: distance.map { min(1, max(0, (0.055 - $0) / 0.035)) }
        )
    }

    private func velocity(at point: Vector3, time: Int64) -> Vector3? {
        guard let motion, time > motion.time, time - motion.time <= 80_000_000 else {
            return nil
        }
        let speed = (point - motion.position) / (Float(time - motion.time) * 1e-9)
        guard speed.length.isFinite, speed.length <= 12 else {
            return nil
        }
        return speed
    }
}
