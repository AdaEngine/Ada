@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Math

struct EditorCinematicSequence: Codable, Equatable, Identifiable, Sendable {
    typealias Pose = SceneCameraTrack.Pose
    typealias Cut = SceneCameraTrack.Cut
    typealias Sample = SceneCameraTrack.Sample
    typealias Interpolation = SceneCameraTrack.Interpolation
    typealias Follow = SceneCameraTrack.Follow

    struct Cue: Codable, Equatable, Identifiable, Sendable {
        enum Kind: String, Codable, CaseIterable, Sendable { case sound, clip, show, hide }
        var id = UUID().uuidString
        var kind: Kind
        var entity: String
        var time: Double
        var clip: String?
    }

    var emissions: [SceneEmissionKey]?

    func applyEmissions(at time: Double, after previous: Double?, resolve: (String) -> Entity?) {
        guard let emissions else {
            return
        }
        for id in Set(emissions.map(\.entity)) {
            guard let entity = resolve(id), var effect = entity.components[ParticleEmitter3D.self],
                  let sample = SceneEmissionKey.sample(emissions, entity: id, at: time, after: previous) else { continue }
            effect.emissionRate = sample.rate
            effect.initialSize = sample.size
            if sample.burst > 0 {
                effect.burstCount = sample.burst
                effect.burstRequest &+= 1
            }
            entity.components[ParticleEmitter3D.self] = effect
        }
    }

    var follows: [String: Follow]?

    func trackPoses(in scene: EditorSceneModel?) -> [Pose] {
        let camera = scene?.entities.first {
            $0.id == scene?.editor?.selectedEntity && $0.components[EditorBuiltInComponentType.camera] != nil
        }
        return poses.filter { camera == nil || camera?.id == $0.camera }.sorted { $0.time < $1.time }
    }

    func referenceFrame(for id: String, parent: String?, matrix: (String) -> Transform3D?) throws -> Transform3D {
        func resolve(_ key: String?) throws -> Transform3D {
            guard let key else {
                return .identity
            }
            guard let result = matrix(key) else { throw Failure.missingBinding(key) }
            return result
        }
        guard let follow = follows?[id] else {
            return try resolve(parent)
        }
        let position = try resolve(follow.target).origin
        let rotation = try resolve(follow.orientation).rotation
        return Transform(rotation: rotation, position: position).matrix
    }

    mutating func rebind(_ id: String, parent: String?, to follow: Follow?, matrix: (String) -> Transform3D?) throws {
        try rebind(id, parent: parent, to: follow, sample: { key, _ in matrix(key) })
    }

    mutating func rebind(_ id: String, parent: String?, to follow: Follow?, sample: (String, Double) -> Transform3D?) throws {
        var updated = self
        var bindings = follows ?? [:]
        bindings[id] = follow
        updated.follows = bindings.isEmpty ? nil : bindings
        for index in poses.indices where poses[index].camera == id {
            let pose = poses[index]
            let frame = try updated.referenceFrame(for: id, parent: parent) { sample($0, pose.time) }
            let oldFrame: Transform3D
            do {
                oldFrame = try referenceFrame(for: id, parent: parent) { sample($0, pose.time) }
            } catch Failure.missingBinding where follow == nil && follows?[id] != nil {
                // A deleted target has no recoverable world frame. Retain the local pose when unlinking.
                continue
            }
            let conversion = frame.inverse * oldFrame
            let local = conversion * Transform(rotation: pose.rotation.normalized, position: pose.position).matrix
            updated.poses[index].position = local.origin
            updated.poses[index].rotation = local.rotation.normalized
        }
        self = updated
    }

    mutating func retime(camera: String, start: Double, length: Double) throws {
        let keys = poses.indices.filter { poses[$0].camera == camera }
        guard let first = keys.map({ poses[$0].time }).min(), let last = keys.map({ poses[$0].time }).max(),
              last > first, start >= 0, length > 0, start + length <= duration else {
            throw Failure.invalidTimeline
        }
        let previous = cuts.firstIndex { $0.camera == camera && $0.time == first }
        if let previous, cuts.indices.contains(where: { $0 != previous && cuts[$0].time == start }) {
            throw Failure.invalidTimeline
        }
        for index in keys {
            let t = (poses[index].time - first) / (last - first)
            poses[index].time = start + length * t
        }
        if let previous { cuts[previous].time = start }
    }

    var version = 1
    var id = UUID().uuidString
    var name: String
    var duration: Double = 8
    var poses: [Pose] = []
    var cuts: [Cut] = []
    var cues: [Cue] = []

    var bindingIDs: Set<String> {
        var ids = shotCameraIDs.union(cues.map(\.entity))
        for follow in (follows ?? [:]).values {
            ids.insert(follow.target)
            if let orientation = follow.orientation { ids.insert(orientation) }
        }
        ids.formUnion((emissions ?? []).map(\.entity))
        return ids
    }
    var shotCameraIDs: Set<String> { Set(poses.map(\.camera) + cuts.map(\.camera)) }

    static func defaultCamera(in scene: EditorSceneModel) -> String? {
        scene.entities.first { entity in
            guard entity.enabled, let camera = entity.components[EditorBuiltInComponentType.camera] else {
                return false
            }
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
        let allIDs = ids + (emissions ?? []).map(\.id)
        guard Set(allIDs).count == allIDs.count, !allIDs.contains("") else { throw Failure.invalidTimeline }
        var times: [String: Set<Double>] = [:]
        for key in emissions ?? [] {
            guard (0...duration).contains(key.time), key.rate.isFinite, key.rate >= 0, key.size.isFinite, key.size > 0,
                  (0...1_000_000).contains(key.burst), times[key.entity, default: []].insert(key.time).inserted else { throw Failure.invalidTimeline }
            guard scene.entities.contains(where: { $0.id == key.entity && $0.components[String(reflecting: ParticleEmitter3D.self)] != nil }) else {
                throw Failure.missingBinding(key.entity)
            }
        }
        let bindings = follows ?? [:]
        func visit(_ id: String, ancestors: Set<String>) throws {
            guard !ancestors.contains(id), let node = scene.entities.first(where: { $0.id == id && $0.enabled }) else {
                throw Failure.missingBinding(id)
            }
            let visited = ancestors.union([id])
            if let binding = bindings[id] {
                try visit(binding.target, ancestors: visited)
                if let orientation = binding.orientation, orientation != binding.target { try visit(orientation, ancestors: visited) }
            }
            if let parent = node.parent { try visit(parent, ancestors: visited) }
        }
        for id in bindings.keys {
            guard shotCameraIDs.contains(id) else { throw Failure.missingBinding(id) }
            try visit(id, ancestors: [])
        }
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
        SceneCameraTrack(poses: poses, cuts: cuts, follows: follows).sample(at: time, fallbackCamera: fallbackCamera)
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
    private var emissionTime: Double? = -.infinity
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
                if camera.isActive { camera.clearFlags.insert(.loadExistingColor) } else if isOverlay { suppressedOverlays.insert(entity.id) }
                entity.components[Camera.self] = camera
            }
            shotCamera.isActive = true
            if let pose = shot.pose, var transform = shotEntity.components[Transform.self] {
                if sequence.follows?[shot.camera] != nil {
                    let frame = try sequence.referenceFrame(for: shot.camera, parent: nil) { id in
                        guard let target = entities[id].flatMap(world.getEntityByID) else {
                            return nil
                        }
                        return target.components[GlobalTransform.self]?.matrix ?? target.components[Transform.self]?.matrix
                    }
                    let owner = shotEntity.components[GlobalTransform.self]?.matrix ?? transform.matrix
                    let parent = owner * transform.matrix.inverse
                    let local = parent.inverse * frame * Transform(rotation: pose.rotation.normalized, position: pose.position).matrix
                    transform.position = local.origin
                    transform.rotation = local.rotation.normalized
                } else {
                    transform.position = pose.position
                    transform.rotation = pose.rotation.normalized
                }
                shotEntity.components[Transform.self] = transform
                if let fov = pose.fieldOfView { shotCamera.fieldOfViewDegrees = fov }
            }
            shotEntity.components[Camera.self] = shotCamera
        }
        sequence.applyEmissions(at: time, after: emissionTime) { entities[$0].flatMap(world.getEntityByID) }
        emissionTime = time
        guard let cueBoundary else {
            return
        }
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

/// One player per Play world. Bind before scene installation, resolve IDs after the scene has moved.
@MainActor
final class EditorSceneSequencePlayer {
    private var playback: EditorCinematicPlayback?
    private var preparation: Task<Void, Never>?
    private var ready = false
    private(set) var elapsed: Double = 0
    private var warning: String?

    func stop() {
        preparation?.cancel()
        preparation = nil
        elapsed = 0
        ready = false
        warning = nil
        playback = nil
    }

    func bind(_ sequence: EditorCinematicSequence?, model: EditorSceneModel, world: World, result: EditorSceneRuntimeLoadResult) {
        stop()
        guard let sequence else {
            return
        }
        do {
            try sequence.validate(in: model)
            let player = EditorCinematicPlayback(sequence, defaultCamera: EditorCinematicSequence.defaultCamera(in: model))
            player.bind(in: world, result: result)
            playback = player
        } catch { warning = error.localizedDescription }
    }

    func advance(world: World, delta: Double) -> String? {
        if let warning {
            stop()
            return warning
        }
        guard let playback else {
            return nil
        }
        if !ready {
            guard preparation == nil else {
                return nil
            }
            preparation = Task { @MainActor [weak self] in
                do {
                    try await playback.prepare(in: world)
                    if !Task.isCancelled { self?.ready = true }
                } catch {
                    if !Task.isCancelled { self?.warning = error.localizedDescription }
                }
            }
            return nil
        }
        let end = playback.sequence.duration
        let next = min(end, elapsed + max(0, delta))
        do {
            try playback.advance(in: world, time: elapsed, cueBoundary: next)
            if elapsed >= end { stop() }
            elapsed = next
        } catch {
            stop()
            return error.localizedDescription
        }
        return nil
    }
}
