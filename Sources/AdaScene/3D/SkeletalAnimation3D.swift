#if canImport(Dispatch) && !os(WASI)
import Dispatch
#endif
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

    var independentClip: Bool {
        evaluationLOD == nil && player.isPlaying && player.clipIndex != nil && player.graph == nil
            && !player.hasPendingGraphEvents && !player.hasActivePoseModifiers && !player.hasActiveRigGraph
    }

    mutating func advanceClip(_ delta: Double, skin: inout SkinnedMesh3DComponent) {
        if appliedPlayer != player.instanceID { lodState = AnimationLOD3DState() }
        player.advance(by: delta, evaluatePose: true, finalizeModifiers: false)
        appliedGeneration = player.poseGeneration
        appliedPlayer = player.instanceID
        skin.updateMatrices(globalTransforms: player.globalTransforms)
    }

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
        updateMatrices(globalTransforms: player.globalTransforms)
    }

    mutating func updateMatrices(globalTransforms: [Transform3D]) {
        guard globalTransforms.indices.contains(meshNodeIndex),
            skin.inverseBindMatrices.count == skin.joints.count,
            skin.joints.allSatisfy({ globalTransforms.indices.contains($0) })
        else {
            return
        }
        let meshGlobal = globalTransforms[meshNodeIndex]
        if meshGlobal == .identity {
            for index in skin.joints.indices {
                matrices[index] = globalTransforms[skin.joints[index]] * skin.inverseBindMatrices[index]
            }
            poseGeneration &+= 1
            return
        }
        guard abs(meshGlobal.determinant) > 0.000001 else {
            return
        }
        let inverseMesh = meshGlobal.inverse
        for index in skin.joints.indices {
            matrices[index] = inverseMesh * globalTransforms[skin.joints[index]] * skin.inverseBindMatrices[index]
        }
        poseGeneration &+= 1
    }
}

// Share only the immutable output arrays during the node pass. Looking up
// a joint must not copy playback state, event queues or IK solver storage.
private struct PresentedPose3D {
    let nodes: [SkeletalRig.Node]
    let poses: [SkeletalJointPose]
    let globals: [Transform3D]
    let morphWeights: [[Float]]
    let animatedMorphNodes: Set<Int>

    init(_ player: borrowing SkeletalAnimationPlayer) {
        #if DEBUG
        SkeletalAnimation3DSystem.poseSnapshotObserver.get()?()
        #endif
        nodes = player.rig.nodes
        poses = player.poses
        globals = player.globalTransforms
        morphWeights = player.morphWeights
        animatedMorphNodes = player.animatedMorphNodes
    }
}

/// Evaluates poses before transform propagation so extraction and shadows observe the same frame.
@PlainSystem(dependencies: [.before(TransformSystem.self), .after(VoxelAnimation3DSystem.self)])
public struct SkeletalAnimation3DSystem {
    #if DEBUG
    static let poseSnapshotObserver = TaskLocal<(@Sendable () -> Void)?>(wrappedValue: nil)
    #endif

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
        var pendingPoses: [Entity.ID: PresentedPose3D] = [:]
        if !advanceClips(into: &pendingPoses) {
            advanceModels(into: &pendingPoses)
        }
        guard !pendingPoses.isEmpty else {
            return
        }
        // Adjacent bones usually belong to the same rig. Recheck the root
        // on every row so interleaved archetypes and paused models stay independent.
        var lastRoot: Entity.ID?
        var lastNodes: [SkeletalRig.Node] = []
        var lastPoses: [SkeletalJointPose] = []
        nodes.batched().updatePairs(ModelNode3DComponent.self, Transform.self) { binding, transform in
            if binding.modelRoot != lastRoot {
                let pose = pendingPoses[binding.modelRoot]
                lastRoot = binding.modelRoot
                lastNodes = pose?.nodes ?? []
                lastPoses = pose?.poses ?? []
            }
            guard lastPoses.indices.contains(binding.nodeIndex),
                lastNodes[binding.nodeIndex].restPose != nil else { return nil }
            let pose = lastPoses[binding.nodeIndex]
            let next = Transform(rotation: pose.rotation, scale: pose.scale, position: pose.translation)
            return transform == next ? nil : next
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
            if let pose = pendingPoses[skin.wrappedValue.modelRoot] {
                skin.wrappedValue.updateMatrices(globalTransforms: pose.globals)
            }
        }
    }

    // Each player owns its clock and pose buffers. The workers touch only disjoint rows.
    // The synchronous join completes before posing scene nodes or exposing the new palettes.
    private func advanceClips(into poses: inout [Entity.ID: PresentedPose3D]) -> Bool {
        #if canImport(Dispatch) && !os(WASI)
        let delta = Double(time.deltaTime)
        return models.batched().withIndependentRows(ModelAnimation3DComponent.self, minimumCount: 64) { rows in
            guard rows.allSatisfy({ $0.1.wrappedValue.independentClip }) else {
                return false
            }
            let batch = 48
            // If each playing model has exactly one skin in the same order, finish
            // that skin while the pose is hot. No node bindings can need a snapshot.
            // A matching archetype can remain empty after its final node leaves the world.
            if nodes.first == nil, morphNodes.first == nil, delta.isFinite, delta >= 0,
               skins.batched().withOrderedWrites(SkinnedMesh3DComponent.self, count: rows.count, { palettes in
                   for j in rows.indices {
                       let value = rows[j].1
                       guard rows[j].0 == palettes[j].wrappedValue.modelRoot,
                             (value.wrappedValue.player.time + delta * value.wrappedValue.player.speed).isFinite else {
                           return false
                       }
                   }
                   DispatchQueue.concurrentPerform(iterations: (rows.count + batch - 1) / batch) { i in
                       for j in i * batch ..< min((i + 1) * batch, rows.count) {
                           let value = rows[j].1
                           value.wrappedValue.advanceClip(delta, skin: &palettes[j].wrappedValue)
                       }
                   }
                   return true
               }) {
                return true
            }
            DispatchQueue.concurrentPerform(iterations: (rows.count + batch - 1) / batch) { i in
                for j in i * batch ..< min((i + 1) * batch, rows.count) {
                    rows[j].1.wrappedValue.player.advance(by: delta, evaluatePose: true, finalizeModifiers: false)
                }
            }
            poses.reserveCapacity(rows.count)
            for (id, value) in rows {
                if value.wrappedValue.appliedPlayer != value.wrappedValue.player.instanceID {
                    value.wrappedValue.lodState = AnimationLOD3DState()
                } else if value.wrappedValue.appliedGeneration == value.wrappedValue.player.poseGeneration {
                    continue
                }
                poses[id] = PresentedPose3D(value.wrappedValue.player)
                value.wrappedValue.appliedGeneration = value.wrappedValue.player.poseGeneration
                value.wrappedValue.appliedPlayer = value.wrappedValue.player.instanceID
            }
            return true
        }
        #else
        return false
        #endif
    }

    private func advanceModels(into pendingPoses: inout [Entity.ID: PresentedPose3D]) {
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
        func update(_ value: inout ModelAnimation3DComponent, root: Entity) {
            if value.appliedPlayer != value.player.instanceID { value.lodState = AnimationLOD3DState() }
            let constrained = value.player.hasActivePoseModifiers || value.player.hasActiveRigGraph
            let inputs = constrained ? snapshot.inputs(for: value, root: root.id) : [:]
            let rigInputs = constrained ? snapshot.rigInputs(for: value, root: root.id) : [:]
            if let settings = value.evaluationLOD {
                value.lodState.advance(
                    player: &value.player,
                    delta: Double(time.deltaTime),
                    settings: settings,
                    transform: root.components[GlobalTransform.self]?.matrix ?? .identity,
                    observers: observers
                )
                if constrained { value.player.finalizePoseModifiers(inputs: inputs, rigInputs: rigInputs) }
            } else if constrained {
                value.player.advance(by: Double(time.deltaTime), modifierInputs: inputs, rigInputs: rigInputs)
            } else {
                value.player.advance(by: Double(time.deltaTime), evaluatePose: true, finalizeModifiers: false)
            }
            for event in value.player.drainGraphEvents() {
                animationEvents.send(ModelAnimation3DEvent(modelRoot: root.id, animation: event))
            }
            if value.appliedPlayer != value.player.instanceID || value.appliedGeneration != value.player.poseGeneration {
                pendingPoses[root.id] = PresentedPose3D(value.player)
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
    }
}
