import Foundation
import Math

/// Scene-time camera keys and hard cuts. Offsets are expressed in the camera's reference frame.
public struct SceneCameraTrack: Equatable, Codable, Sendable {
    public enum Interpolation: String, Codable, Sendable, CaseIterable {
        case linear, smooth, hold

        public func fraction(_ t: Float) -> Float {
            switch self {
            case .linear: t
            case .smooth: t * t * (3 - 2 * t)
            case .hold: 0
            }
        }
    }

    public struct Pose: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID().uuidString
        public var camera: String
        public var time: Double
        public var position: Vector3
        public var rotation: Quat
        public var fieldOfView: Float?
        public var interpolation: Interpolation?

        public init(
            id: String = UUID().uuidString,
            camera: String,
            time: Double,
            position: Vector3,
            rotation: Quat,
            fieldOfView: Float? = nil,
            interpolation: Interpolation? = nil
        ) {
            self.id = id
            self.camera = camera
            self.time = time
            self.position = position
            self.rotation = rotation
            self.fieldOfView = fieldOfView
            self.interpolation = interpolation
        }
    }

    public struct Cut: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID().uuidString
        public var camera: String
        public var time: Double

        public init(id: String = UUID().uuidString, camera: String, time: Double) {
            self.id = id
            self.camera = camera
            self.time = time
        }
    }

    public struct Sample: Equatable, Sendable {
        public let camera: String
        public let pose: Pose?

        public init(camera: String, pose: Pose?) {
            self.camera = camera
            self.pose = pose
        }
    }

    public struct Follow: Codable, Equatable, Sendable {
        public var target: String
        public var orientation: String?

        public init(target: String, orientation: String? = nil) {
            self.target = target
            self.orientation = orientation
        }
    }

    public var poses: [Pose]
    public var cuts: [Cut]
    public var follows: [String: Follow]?

    public init(poses: [Pose], cuts: [Cut], follows: [String: Follow]? = nil) {
        self.poses = poses
        self.cuts = cuts
        self.follows = follows
    }

    public func sample(at time: Double, fallbackCamera: String? = nil) -> Sample? {
        guard !poses.isEmpty || !cuts.isEmpty else {
            return nil
        }
        let sortedCuts = cuts.sorted { $0.time < $1.time }
        guard let camera = sortedCuts.last(where: { $0.time <= time })?.camera
                ?? poses.min(by: { $0.time < $1.time })?.camera ?? fallbackCamera ?? sortedCuts.first?.camera else { return nil }
        let keys = poses.filter { $0.camera == camera }.sorted { $0.time < $1.time }
        guard let first = keys.first else {
            return Sample(camera: camera, pose: nil)
        }
        let left = keys.last(where: { $0.time <= time }) ?? first
        var pose = left
        let zoomKeys = keys.compactMap { key in key.fieldOfView.map { (time: key.time, value: $0, curve: key.interpolation ?? .linear) } }
        if let zoom = zoomKeys.last(where: { $0.time <= time }) ?? zoomKeys.first {
            if time > zoom.time, let next = zoomKeys.first(where: { $0.time > time }) {
                pose.fieldOfView = lerpf(zoom.value, next.value, zoom.curve.fraction(Float((time - zoom.time) / (next.time - zoom.time))))
            } else { pose.fieldOfView = zoom.value }
        }
        guard time > left.time, let right = keys.first(where: { $0.time > time }) else {
            return Sample(camera: camera, pose: pose)
        }
        let fraction = (left.interpolation ?? .linear).fraction(Float((time - left.time) / (right.time - left.time)))
        pose.position = lerp(left.position, right.position, fraction)
        let a = left.rotation.normalized
        let b = right.rotation.normalized
        let sign: Float = a.dot(b) < 0 ? -1 : 1
        pose.rotation = Quat(
            x: lerpf(a.x, b.x * sign, fraction),
            y: lerpf(a.y, b.y * sign, fraction),
            z: lerpf(a.z, b.z * sign, fraction),
            w: lerpf(a.w, b.w * sign, fraction)
        ).normalized
        return Sample(camera: camera, pose: pose)
    }
}

/// Optional time input for project-specific renderers embedded in Scene View.
public protocol SceneTimelinePreview: AnyObject {
    /// Emitters drawn by the project's own render pass, excluded from the standard particle pass.
    var customEmitterIDs: [String] { get }
    func setPreviewTime(_ seconds: Double?, sequenceID: String?)
    func referenceMatrix(for id: String, at time: Double) -> Transform3D?
}

public extension SceneTimelinePreview {
    var customEmitterIDs: [String] { [] }
}

/// A burst is an edge event. Rate and size are continuous channels.
public struct SceneEmissionKey: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var entity: String
    public var time: Double
    public var rate: Float
    public var size: Float
    public var burst: Int

    public init(id: String = UUID().uuidString, entity: String, time: Double, rate: Float, size: Float, burst: Int = 0) {
        self.id = id
        self.entity = entity
        self.time = time
        self.rate = rate
        self.size = size
        self.burst = burst
    }

    public static func sample(_ keys: [Self], entity: String, at time: Double, after previous: Double?) -> Self? {
        var before: Self?
        var next: Self?
        var count = 0
        for key in keys where key.entity == entity {
            if key.time <= time {
                if key.time > (before?.time ?? -.infinity) { before = key }
                if let previous, key.time > previous { count = min(1_000_000, count + min(1_000_000, max(0, key.burst))) }
            } else if key.time < (next?.time ?? .infinity) {
                next = key
            }
        }
        guard var result = before ?? next else {
            return nil
        }
        if let before, let next {
            let t = Float((time - before.time) / (next.time - before.time))
            result.rate = lerpf(before.rate, next.rate, t)
            result.size = lerpf(before.size, next.size, t)
        }
        result.burst = count
        return result
    }
}
