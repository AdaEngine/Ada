@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Math

struct EditorCinematicSequence: Codable, Equatable, Identifiable, Sendable {
    struct Pose: Codable, Equatable, Identifiable, Sendable {
        var id = UUID().uuidString
        var camera: String
        var time: Double
        var position: Vector3
        var rotation: Quat
        var fieldOfView: Float?
    }

    struct Cut: Codable, Equatable, Identifiable, Sendable {
        var id = UUID().uuidString
        var camera: String
        var time: Double
    }

    struct Cue: Codable, Equatable, Identifiable, Sendable {
        enum Kind: String, Codable, CaseIterable, Sendable { case sound, clip, show, hide }
        var id = UUID().uuidString
        var kind: Kind
        var entity: String
        var time: Double
        var clip: String?
    }

    struct Sample: Equatable, Sendable {
        let camera: String
        let pose: Pose?
    }

    var version = 1
    var id = UUID().uuidString
    var name: String
    var duration: Double = 8
    var poses: [Pose] = []
    var cuts: [Cut] = []
    var cues: [Cue] = []

    var bindingIDs: Set<String> { Set(poses.map(\.camera) + cuts.map(\.camera) + cues.map(\.entity)) }
    var shotCameraIDs: Set<String> { Set(poses.map(\.camera) + cuts.map(\.camera)) }

    static func defaultCamera(in scene: EditorSceneModel) -> String? {
        scene.entities.first { entity in
            guard entity.enabled, let camera = entity.components[EditorBuiltInComponentType.camera] else { return false }
            return camera["isActive"]?.boolValue != false
        }?.id
    }

    func validate(in scene: EditorSceneModel) throws {
        guard version == 1, !id.isEmpty, duration.isFinite, duration > 0,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              poses.allSatisfy({ (0...duration).contains($0.time) }),
              cuts.allSatisfy({ (0..<duration).contains($0.time) }),
              cues.allSatisfy({ (0..<duration).contains($0.time) }),
              Set(cuts.map(\.time)).count == cuts.count else { throw Failure.invalidTimeline }
        let ids = poses.map(\.id) + cuts.map(\.id) + cues.map(\.id)
        guard Set(ids).count == ids.count, !ids.contains("") else { throw Failure.invalidTimeline }
        for id in shotCameraIDs {
            guard scene.entities.contains(where: { $0.id == id && $0.enabled && $0.components[EditorBuiltInComponentType.camera] != nil }) else {
                throw Failure.missingBinding(id)
            }
            let keys = poses.filter { $0.camera == id }
            guard Set(keys.map(\.time)).count == keys.count else { throw Failure.invalidTimeline }
        }
        for pose in poses {
            let values = [pose.position.x, pose.position.y, pose.position.z, pose.rotation.x, pose.rotation.y, pose.rotation.z, pose.rotation.w]
            guard values.allSatisfy(\.isFinite), pose.rotation.squaredLength.isFinite, pose.rotation.squaredLength > 0,
                  pose.fieldOfView.map({ (1...179).contains($0) }) ?? true else { throw Failure.invalidTimeline }
        }
        for cue in cues {
            guard let entity = scene.entities.first(where: { $0.id == cue.entity && $0.enabled }) else { throw Failure.missingBinding(cue.entity) }
            switch cue.kind {
            case .sound:
                guard let source = entity.components[EditorBuiltInComponentType.audioSource]?["source"]?.stringValue, !source.isEmpty else {
                    throw Failure.missingBinding(cue.entity)
                }
            case .clip:
                guard let clip = cue.clip, !clip.isEmpty else { throw Failure.missingBinding(cue.entity) }
            default: break
            }
        }
    }

    func sample(at time: Double, fallbackCamera: String? = nil) -> Sample? {
        let sortedCuts = cuts.sorted { $0.time < $1.time }
        guard let camera = sortedCuts.last(where: { $0.time <= time })?.camera
                ?? poses.min(by: { $0.time < $1.time })?.camera ?? fallbackCamera ?? sortedCuts.first?.camera else { return nil }
        let keys = poses.filter { $0.camera == camera }.sorted { $0.time < $1.time }
        guard let first = keys.first else { return Sample(camera: camera, pose: nil) }
        let left = keys.last(where: { $0.time <= time }) ?? first
        var pose = left
        let zoomKeys = keys.compactMap { key in key.fieldOfView.map { (time: key.time, value: $0) } }
        if let zoom = zoomKeys.last(where: { $0.time <= time }) ?? zoomKeys.first {
            if time > zoom.time, let next = zoomKeys.first(where: { $0.time > time }) {
                pose.fieldOfView = lerpf(zoom.value, next.value, Float((time - zoom.time) / (next.time - zoom.time)))
            } else { pose.fieldOfView = zoom.value }
        }
        guard time > left.time, let right = keys.first(where: { $0.time > time }) else { return Sample(camera: camera, pose: pose) }
        let fraction = Float((time - left.time) / (right.time - left.time))
        pose.position = lerp(left.position, right.position, fraction)
        let a = left.rotation.normalized
        let b = right.rotation.normalized
        let sign: Float = a.dot(b) < 0 ? -1 : 1
        pose.rotation = Quat(
            x: lerpf(a.x, b.x * sign, fraction), y: lerpf(a.y, b.y * sign, fraction),
            z: lerpf(a.z, b.z * sign, fraction), w: lerpf(a.w, b.w * sign, fraction)
        ).normalized
        return Sample(camera: camera, pose: pose)
    }

    func cues(from lowerBound: Double, before upperBound: Double) -> [Cue] {
        cues.enumerated().filter { ($0.element.time >= lowerBound) && $0.element.time < upperBound }
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
    }

    func cues(after previous: Double?, through time: Double) -> [Cue] {
        cues.enumerated().filter { ($0.element.time > (previous ?? -.infinity)) && $0.element.time <= time }
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
    }

    enum Failure: LocalizedError {
        case invalidTimeline, staleRevision, unavailable
        case missingBinding(String)

        var errorDescription: String? {
            switch self {
            case .invalidTimeline: "Check the sequence duration, key times and camera values."
            case .staleRevision: "The scene has changed. Read the current revision and retry."
            case .unavailable: "Open a writable scene and select a cinematic sequence."
            case let .missingBinding(id): "The sequence target is unavailable: \(id)"
            }
        }
    }
}

@MainActor
final class EditorCinematicPlayback {
    private struct Binding: Component {
        let id: String
    }

    let sequence: EditorCinematicSequence
    let defaultCamera: String?
    private let shotCameraIDs: Set<String>
    private var entities: [String: Entity.ID] = [:]
    private var audioAssets: [AssetHandle<AudioResource>] = []
    private var suppressedOverlays: Set<Entity.ID> = []

    init(_ sequence: EditorCinematicSequence, defaultCamera: String?) {
        self.sequence = sequence
        self.defaultCamera = defaultCamera
        self.shotCameraIDs = sequence.shotCameraIDs.union([defaultCamera].compactMap { $0 })
    }

    func bind(in world: World, result: EditorSceneRuntimeLoadResult) {
        for id in sequence.bindingIDs.union([defaultCamera].compactMap { $0 }) {
            if let runtimeID = result.entitiesByEditorID[id] {
                world.getEntityByID(runtimeID)?.components[Binding.self] = Binding(id: id)
            }
        }
    }

    func prepare(in world: World) async throws {
        for entity in world.getEntities() {
            if let binding = entity.components[Binding.self] { entities[binding.id] = entity.id }
        }
        var loadedSounds: Set<String> = []
        for cue in sequence.cues {
            guard let entity = entities[cue.entity].flatMap(world.getEntityByID) else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
            if cue.kind == .sound, let sound = entity.components[AudioSource.self], loadedSounds.insert(sound.source).inserted {
                audioAssets.append(try await AssetsManager.load(AudioResource.self, at: sound.source))
            }
            if cue.kind == .clip, let clip = cue.clip,
               entity.components[KeyframeAnimator.self]?.clipsByName[clip] == nil {
                let player = Self.modelEntity(for: entity, in: world)?.components[ModelAnimation3DComponent.self]?.player
                guard player?.clips.contains(where: { $0.name == clip }) == true else { throw EditorCinematicSequence.Failure.missingBinding(clip) }
            }
        }
    }

    func advance(in world: World, time: Double, cueBoundary: Double?) throws {
        if let shot = sequence.sample(at: time, fallbackCamera: defaultCamera) {
            guard let entityID = entities[shot.camera], let shotEntity = world.getEntityByID(entityID),
                  var shotCamera = shotEntity.components[Camera.self] else { throw EditorCinematicSequence.Failure.missingBinding(shot.camera) }
            for entity in world.getEntities() where entity.id != shotEntity.id {
                guard var camera = entity.components[Camera.self] else { continue }
                if suppressedOverlays.remove(entity.id) != nil { camera.isActive = true }
                guard camera.isActive else { continue }
                let isShot = entity.components[Binding.self].map { shotCameraIDs.contains($0.id) } ?? false
                let isOverlay = entity.components[CameraRenderGraph.self]?.subgraphLabel == .main2D && Self.isOverlay(camera, isShot: isShot)
                camera.isActive = isOverlay && camera.renderOrder > shotCamera.renderOrder
                camera.clearFlags.remove(.loadExistingColor)
                if camera.isActive { camera.clearFlags.insert(.loadExistingColor) }
                else if isOverlay { suppressedOverlays.insert(entity.id) }
                entity.components[Camera.self] = camera
            }
            shotCamera.isActive = true
            if let pose = shot.pose, var transform = shotEntity.components[Transform.self] {
                transform.position = pose.position
                transform.rotation = pose.rotation.normalized
                shotEntity.components[Transform.self] = transform
                if let fov = pose.fieldOfView { shotCamera.fieldOfViewDegrees = fov }
            }
            shotEntity.components[Camera.self] = shotCamera
        }
        guard let cueBoundary else { return }
        for cue in sequence.cues(from: time, before: cueBoundary) {
            guard let entity = entities[cue.entity].flatMap(world.getEntityByID) else {
                throw EditorCinematicSequence.Failure.missingBinding(cue.entity)
            }
            try Self.perform(cue, on: entity, in: world)
        }
    }

    static func isOverlay(_ camera: Camera, isShot: Bool) -> Bool {
        camera.isActive && !isShot && !camera.clearFlags.contains(.solid)
            && camera.temporalUpscaling == nil && camera.pixelPerfect == nil && camera.postEffect == nil
    }

    private static func modelEntity(for owner: Entity, in world: World) -> Entity? {
        owner.components[Model3DSourceState.self]?.rootEntityID.flatMap(world.getEntityByID)
    }

    static func perform(_ cue: EditorCinematicSequence.Cue, on entity: Entity, in world: World) throws {
        switch cue.kind {
        case .sound:
            guard var source = entity.components[AudioSource.self] else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
            source.play = true
            entity.components[AudioSource.self] = source
        case .clip:
            guard let clip = cue.clip else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
            if var animator = entity.components[KeyframeAnimator.self], animator.clipsByName[clip] != nil {
                animator.playClip(by: clip)
                entity.components[KeyframeAnimator.self] = animator
            } else if let model = modelEntity(for: entity, in: world), var animation = model.components[ModelAnimation3DComponent.self] {
                try animation.player.play(clip, transitionDuration: 0, startTime: 0)
                model.components[ModelAnimation3DComponent.self] = animation
                if var playback = entity.components[ModelAnimationPlayback3DComponent.self] {
                    playback.clip = clip
                    playback.isPlaying = true
                    entity.components[ModelAnimationPlayback3DComponent.self] = playback
                }
            } else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
        case .show, .hide:
            entity.components[Visibility.self] = cue.kind == .show ? .visible : .hidden
        }
    }
}
