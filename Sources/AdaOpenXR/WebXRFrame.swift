#if os(WASI)
import AdaEngine
import JavaScriptKit

struct OpenXRFailure: Error, CustomStringConvertible {
    let description: String
}

private func matrix(_ value: JSValue) -> Transform3D? {
    guard let array = JSTypedArray<Float>(from: value), array.length == 16 else {
        return nil
    }
    return unsafe array.withUnsafeBytes { data in
        guard unsafe data.allSatisfy(\.isFinite) else {
            return nil
        }
        func column(_ i: Int) -> Vector4 { unsafe [data[i], data[i + 1], data[i + 2], data[i + 3]] }
        return Transform3D(column(0), column(4), column(8), column(12))
    }
}

struct WebPose: Sendable {
    let transform: Transform3D

    init?(_ value: JSValue) {
        guard var pose = matrix(value) else {
            return nil
        }
        // Mirror the WebXR basis on both sides, including the translation.
        pose.x.z *= -1
        pose.y.z *= -1
        pose.z.x *= -1
        pose.z.y *= -1
        pose.w.z *= -1
        transform = pose
    }

    init() { transform = .identity }
}

struct WebEye: Sendable {
    let pose: WebPose
    let projection: Transform3D
    let width: Int
    let height: Int
    let rgba = true

    init?(_ value: JSValue) {
        guard let view = value.object, let pose = WebPose(view.pose), var projection = matrix(view.projection),
              let width = view.width.number, let height = view.height.number,
              (1...16384).contains(width), (1...16384).contains(height) else { return nil }
        // WebGPU already uses zero-to-one depth. Only view-space Z changes sign.
        projection.z *= -1
        self.pose = pose
        self.projection = projection
        self.width = Int(width)
        self.height = Int(height)
    }
}

struct EyeProjection: CameraProjection {
    let matrix: Transform3D
    var near: Float { 0.05 }
    var far: Float { 100 }

    init(_ view: WebEye) { matrix = view.projection }
    func makeClipView() -> Transform3D { matrix }
    mutating func updateView(width: Float, height: Float) {}
}

struct XRControllerSample: Sendable {
    var grip = WebPose()
    var aim = WebPose()
    var velocity = Vector3.zero
    var gripValid = false
    var aimValid = false
    var velocityValid = false
    var reset = false
    var active = 0
    var trigger: Float = 0
    var squeeze: Float = 0
    var stickX: Float = 0
    var stickY: Float = 0
    var click = false
    var primary = false
    var secondary = false
    var joints: [OpenXRJointSample?] = []

    init(_ source: JSObject? = nil) {
        guard let source else {
            return
        }
        if let samples = source.joints.object {
            joints = OpenXRJoint.allCases.map { joint in
                guard let sample = samples[joint.rawValue].object, let pose = WebPose(sample.pose) else {
                    return nil
                }
                return OpenXRJointSample(pose: pose.transform, radius: sample.radius.number.map { Float($0) })
            }
            return
        }
        guard let grip = WebPose(source.grip) else {
            return
        }
        self.grip = grip
        gripValid = true
        if let aim = WebPose(source.aim) {
            self.aim = aim
            aimValid = true
        }
        if let v = source.velocity.object, let x = v.x.number, let y = v.y.number, let z = v.z.number {
            velocity = Vector3(Float(x), Float(y), Float(z))
            velocityValid = velocity.length.isFinite && velocity.length <= 12
        }
        if let value = source.trigger.number { trigger = Float(value); active |= 4 }
        if let value = source.squeeze.number { squeeze = Float(value); active |= 8 }
    }
}

struct XRTrackedFrame: Sendable {
    let head: WebPose
    let views: [WebEye]
    let hands: (XRControllerSample, XRControllerSample)
    let time: Int64
    let reset: Bool
    let floor: Bool
    let floorY: Float
    let focused = true

    init?(_ value: JSValue) {
        guard let frame = value.object, let head = WebPose(frame.head),
              let time = frame.time.number, time.isFinite, (0...9e12).contains(time),
              let views = frame.views.object, let count = views.length.number, count == 1 || count == 2 else { return nil }
        self.head = head
        self.time = Int64(time * 1_000_000)
        self.views = (0..<Int(count)).compactMap { WebEye(views[$0]) }
        guard self.views.count == Int(count) else {
            return nil
        }
        reset = frame.reset.boolean == true
        floor = frame.floor.boolean == true
        floorY = Float(frame.floorY.number ?? 0)
        hands = (XRControllerSample(frame.left.object), XRControllerSample(frame.right.object))
    }
}
#endif
