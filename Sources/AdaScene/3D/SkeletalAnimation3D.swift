import AdaAnimation
import AdaAssets
import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaTransform
import AdaUtils
import Foundation
import Math

/// A graph marker crossed by a model's playback clock. Receive with `Events<ModelAnimation3DEvent>`.
public struct ModelAnimation3DEvent: Event, Sendable {
    public let modelRoot: Entity.ID
    public let animation: AnimationGraphEvent

    public init(modelRoot: Entity.ID, animation: AnimationGraphEvent) {
        self.modelRoot = modelRoot
        self.animation = animation
    }
}

/// Instance-local pose and named clip playback on the model root entity.
public struct ModelAnimation3DComponent: Component {
    public var player: SkeletalAnimationPlayer
    public var evaluationLOD: AnimationLOD3DSettings?
    /// Scene-local stable marker bindings, separate from reusable model-space modifier resources.
    public var modifierBindings: [String: AnimationIKBinding3D] = [:]
    public var rigBindings: [String: AnimationRigSceneBinding] = [:]
    public var modifierNamespace = ""
    var lodState = AnimationLOD3DState()
    var appliedGeneration: UInt64?
    var appliedPlayer: UUID?

    var canSkipUpdate: Bool {
        evaluationLOD == nil && !player.isPlaying && !player.hasPendingGraphEvents && !player.hasActivePoseModifiers
            && (!player.hasActiveRigGraph || rigBindings.isEmpty)
            && appliedPlayer == player.instanceID && appliedGeneration == player.poseGeneration
    }

    public init(player: SkeletalAnimationPlayer) { self.player = player }
}

/// Identifies a mesh or rig node within its instantiated model.
public struct ModelNode3DComponent: Component {
    public let modelRoot: Entity.ID
    public let nodeIndex: Int

    public init(modelRoot: Entity.ID, nodeIndex: Int) {
        self.modelRoot = modelRoot
        self.nodeIndex = nodeIndex
    }
}

/// A mesh instance's skin binding and model-local joint palette.
public struct SkinnedMesh3DComponent: Component {
    public let modelRoot: Entity.ID
    public let meshNodeIndex: Int
    public let skin: GLTFImportResult.Skin
    public private(set) var matrices: [Transform3D]
    public private(set) var poseGeneration: UInt64 = 0
    public let paletteID = UUID()

    public init(modelRoot: Entity.ID, meshNodeIndex: Int, skin: GLTFImportResult.Skin) {
        self.modelRoot = modelRoot
        self.meshNodeIndex = meshNodeIndex
        self.skin = skin
        self.matrices = Array(repeating: .identity, count: skin.joints.count)
    }

    /// Keeps the copied pose while giving the destination mesh its own palette identity.
    func remapped(to modelRoot: Entity.ID) -> Self {
        var copy = Self(modelRoot: modelRoot, meshNodeIndex: meshNodeIndex, skin: skin)
        copy.matrices = matrices
        copy.poseGeneration = poseGeneration
        return copy
    }

    public mutating func updateMatrices(using player: SkeletalAnimationPlayer) {
        guard player.globalTransforms.indices.contains(meshNodeIndex),
            skin.inverseBindMatrices.count == skin.joints.count,
            skin.joints.allSatisfy({ player.globalTransforms.indices.contains($0) })
        else {
            return
        }
        let meshGlobal = player.globalTransforms[meshNodeIndex]
        guard abs(meshGlobal.determinant) > 0.000001 else {
            return
        }
        let inverseMesh = meshGlobal.inverse
        for index in skin.joints.indices {
            matrices[index] = inverseMesh * player.globalTransforms[skin.joints[index]] * skin.inverseBindMatrices[index]
        }
        poseGeneration &+= 1
    }
}

/// Evaluates poses before transform propagation so extraction and shadows observe the same frame.
@PlainSystem(dependencies: [.before(TransformSystem.self), .after(VoxelAnimation3DSystem.self)])
public struct SkeletalAnimation3DSystem {
    @Query<Entity, Ref<ModelAnimation3DComponent>> private var models
    @Query<ModelNode3DComponent, Ref<Transform>> private var nodes
    @Query<Ref<SkinnedMesh3DComponent>> private var skins
    @Query<ModelNode3DComponent, Ref<MorphWeights3DComponent>> private var morphNodes
    @Res<DeltaTime> private var time
    @EventsSender<ModelAnimation3DEvent> private var animationEvents
    @Query<Camera, CameraRenderGraph> private var cameras
    @Query<GlobalTransform> private var transformAccess
    @Query<Entity, Transform> private var currentTransforms
    @Query<Entity, RelationshipComponent> private var currentRelationships
    @Query<Entity, AnimationSceneIdentity3D> private var sceneIdentities
    @Query<Entity, Model3DSource> private var modelSources

    public init(world _: World) {}

    public func update(context _: UpdateContext) {
        _ = transformAccess.wrappedValue
        var snapshot = AnimationIKSnapshot3D()
        var needsSnapshot = false
        models.batched().forEach { root, animation in
            snapshot.roots.insert(root.id)
            let value = animation.wrappedValue
            needsSnapshot = needsSnapshot || value.player.hasActivePoseModifiers || (value.player.hasActiveRigGraph && !value.rigBindings.isEmpty)
        }
        if needsSnapshot {
            currentTransforms.batched().forEach { entity, transform in snapshot.locals[entity.id] = transform.matrix }
            currentRelationships.batched().forEach { entity, relationship in snapshot.parents[entity.id] = relationship.parent }
            sceneIdentities.batched().forEach { entity, identity in snapshot.insert(identity, entity: entity.id) }
            let parents = Set(snapshot.roots.compactMap { snapshot.parents[$0] })
            modelSources.batched().forEach { owner, _ in
                if parents.contains(owner.id) { snapshot.modelOwners.insert(owner.id) }
            }
        }
        var observers: [AnimationLOD3DObserver] = []
        cameras.batched().forEach { camera, graph in
            if camera.isActive, graph.subgraphLabel == .main3D {
                observers.append(.init(camera: camera))
            }
        }
        var pendingPoses: [Entity.ID: SkeletalAnimationPlayer] = [:]
        func update(_ value: inout ModelAnimation3DComponent, root: Entity) {
            if value.appliedPlayer != value.player.instanceID { value.lodState = AnimationLOD3DState() }
            if let settings = value.evaluationLOD {
                value.lodState.advance(
                    player: &value.player,
                    delta: Double(time.deltaTime),
                    settings: settings,
                    transform: root.components[GlobalTransform.self]?.matrix ?? .identity,
                    observers: observers
                )
            } else {
                value.player.advance(by: Double(time.deltaTime), evaluatePose: true, finalizeModifiers: false)
            }
            if value.player.hasActivePoseModifiers || value.player.hasActiveRigGraph {
                let inputs = snapshot.inputs(for: value, root: root.id)
                let rigInputs = snapshot.rigInputs(for: value, root: root.id)
                value.player.finalizePoseModifiers(inputs: inputs, rigInputs: rigInputs)
            }
            for event in value.player.drainGraphEvents() {
                animationEvents.send(ModelAnimation3DEvent(modelRoot: root.id, animation: event))
            }
            if value.appliedPlayer != value.player.instanceID || value.appliedGeneration != value.player.poseGeneration {
                pendingPoses[root.id] = value.player
                value.appliedGeneration = value.player.poseGeneration
                value.appliedPlayer = value.player.instanceID
            }
        }
        models.batched().forEach { root, animation in
            // Borrow when checking for work, then update the player's solver scratch in place.
            guard !animation.wrappedValue.canSkipUpdate else {
                return
            }
            update(&animation.wrappedValue, root: root)
        }
        guard !pendingPoses.isEmpty else {
            return
        }
        // Process node columns directly; static and paused model hierarchies need no grouping or pose writes.
        nodes.batched().forEach { binding, transform in
            guard let player = pendingPoses[binding.modelRoot], player.poses.indices.contains(binding.nodeIndex),
                player.rig.nodes[binding.nodeIndex].restPose != nil else { return }
            let pose = player.poses[binding.nodeIndex]
            let next = Transform(rotation: pose.rotation, scale: pose.scale, position: pose.translation)
            if transform.wrappedValue != next { transform.wrappedValue = next }
        }
        morphNodes.batched().forEach { binding, component in
            guard let player = pendingPoses[binding.modelRoot], player.morphWeights.indices.contains(binding.nodeIndex),
                player.animatedMorphNodes.contains(binding.nodeIndex) else { return }
            let weights = player.morphWeights[binding.nodeIndex]
            // Preserve authored weights on nodes that no clip animates.
            if !weights.isEmpty, component.wrappedValue.weights.count == weights.count, component.wrappedValue.weights != weights {
                component.wrappedValue.weights = weights
            }
        }
        skins.batched().forEach { skin in
            if let player = pendingPoses[skin.wrappedValue.modelRoot] { skin.wrappedValue.updateMatrices(using: player) }
        }
    }
}
