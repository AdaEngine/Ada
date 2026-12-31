import AdaAnimation
import AdaApp
import AdaAssets
import AdaECS
@testable import AdaScene
import AdaTransform
import Math
import Testing

@MainActor
@Suite(.serialized)
struct SkeletalIKPlaybackTests {
    @Test(arguments: [false, true])
    func pausedMovingTargetsPublishTheSamePoseToNodesAndSkin(withLOD: Bool) async throws {
        let world = World()
        let app = AppWorlds(main: world)
        app.addPlugin(TransformPlugin()).addPlugin(Model3DPlugin())
        let fixture = try makeInstance(world: world, namespace: "first", withLOD: withLOD)
        try await app.build()
        for target: Vector3 in [[12, 2, 0], [10, 4, 0], [8, 2, 0]] {
            fixture.marker.components[Transform.self]?.position = target
            await world.runScheduler(.postUpdate, deltaTime: 0.01)
            let animation = try #require(fixture.root.components[ModelAnimation3DComponent.self])
            let endpoint = animation.player.globalTransforms[2].origin
            #expect((endpoint - (target - Vector3(10, 0, 0)) / 2).length < 0.0002)
            let palette = try #require(fixture.mesh.components[SkinnedMesh3DComponent.self])
            #expect((palette.matrices[0].origin - endpoint).length < 0.0001)
            let node = try #require(fixture.end.components[GlobalTransform.self])
            #expect((node.matrix.origin - target).length < 0.0003)
            #expect(animation.player.time == 0)
            var player = animation.player
            #expect(player.drainGraphEvents().isEmpty)
            if withLOD { #expect(animation.lodState.target == animation.player.basePoses) }
        }
        world.removeEntity(fixture.marker.id)
        await world.runScheduler(.postUpdate, deltaTime: 0)
        let animation = try #require(fixture.root.components[ModelAnimation3DComponent.self])
        #expect(animation.player.modifierDiagnostics.first?.status == .invalidTarget)
        #expect(animation.player.poses == animation.player.basePoses)
    }

    @Test
    func targetsUnderAnotherAnimatedRigAreRejectedAndInstancesRemainIndependent() async throws {
        let world = World()
        let app = AppWorlds(main: world)
        app.addPlugin(TransformPlugin()).addPlugin(Model3DPlugin())
        let first = try makeInstance(world: world, namespace: "first", withLOD: false)
        let second = try makeInstance(world: world, namespace: "second", withLOD: false)
        second.marker.components[Transform.self]?.position = [10, 4, 0]
        try await app.build()
        await world.runScheduler(.postUpdate, deltaTime: 0)
        let firstPose = try #require(first.root.components[ModelAnimation3DComponent.self]?.player.poses)
        let secondPose = try #require(second.root.components[ModelAnimation3DComponent.self]?.player.poses)
        #expect(firstPose != secondPose)
        second.root.addChild(first.marker)
        await world.runScheduler(.postUpdate, deltaTime: 0)
        let rejected = try #require(first.root.components[ModelAnimation3DComponent.self])
        #expect(rejected.player.modifierDiagnostics.first?.status == .invalidTarget)
        #expect(rejected.player.poses == rejected.player.basePoses)
        #expect(second.root.components[ModelAnimation3DComponent.self]?.player.poses == secondPose)
    }

    @Test
    func activeBoundClipBuildsOnePoseForTheMarkerAndSkin() async throws {
        let world = World()
        let app = AppWorlds(main: world)
        app.addPlugin(TransformPlugin()).addPlugin(Model3DPlugin())
        let fixture = try makeInstance(world: world, namespace: "active", withLOD: false)
        var animation = try #require(fixture.root.components[ModelAnimation3DComponent.self])
        let rig = animation.player.rig
        let rest = try #require(rig.nodes[0].restPose)
        let track = try SkeletalAnimationTrack(
            nodeIndex: 0,
            path: .translation,
            interpolation: .linear,
            times: [0, 1],
            values: [Vector4(rest.translation, 0), Vector4(0.5, 0, 0, 0)]
        )
        var player = try SkeletalAnimationPlayer(rig: rig, clips: [.init(name: "Approach", tracks: [track])])
        try player.setPoseModifiers(animation.player.poseModifiers, binding: .init(rig: rig, sourceAsset: "Robot.glb"))
        try player.play("Approach", transitionDuration: 0)
        animation.player = player
        fixture.root.components[ModelAnimation3DComponent.self] = animation
        fixture.marker.components[Transform.self]?.position = [10, 3, 0]
        try await app.build()
        let previousGeneration = try #require(fixture.root.components[ModelAnimation3DComponent.self]?.player.poseGeneration)

        await world.runScheduler(.postUpdate, deltaTime: 0.25)
        let updated = try #require(fixture.root.components[ModelAnimation3DComponent.self]?.player)
        let node = try #require(fixture.end.components[GlobalTransform.self])
        let skin = try #require(fixture.mesh.components[SkinnedMesh3DComponent.self])
        #expect(updated.time == 0.25)
        #expect(updated.poseGeneration == previousGeneration + 1)
        #expect((node.matrix.origin - Vector3(10, 3, 0)).length < 0.001)
        #expect((skin.matrices[0].origin - updated.globalTransforms[2].origin).length < 0.0001)
    }

    @Test
    func fullBodyRigResolvesExternalMarkerAndPublishesTheSameSkinAndNodePose() async throws {
        let world = World()
        let app = AppWorlds(main: world)
        app.addPlugin(TransformPlugin()).addPlugin(Model3DPlugin())
        let fixture = try makeInstance(world: world, namespace: "rig", withLOD: true)
        var animation = try #require(fixture.root.components[ModelAnimation3DComponent.self])
        let binding = AnimationRigBinding(rig: animation.player.rig, sourceAsset: "Robot.glb")
        try animation.player.setPoseModifiers([], binding: binding)
        let graph = AnimationRigGraph(
            binding: binding,
            controls: [.init(id: "reach", name: "Reach")],
            solver: .init(root: "node-0", effectors: [.init(control: "reach", bone: "node-2", rotationWeight: 1)])
        )
        try animation.player.setRigGraph(graph)
        animation.rigBindings = ["reach": .init(entity: "target")]
        fixture.root.components[ModelAnimation3DComponent.self] = animation
        try await app.build()

        fixture.marker.components[Transform.self]?.position = [10, 3, 0]
        fixture.marker.components[Transform.self]?.rotation = Quat(axis: [0, 0, 1], angle: .pi / 2)
        await world.runScheduler(.postUpdate, deltaTime: 0)
        let player = try #require(fixture.root.components[ModelAnimation3DComponent.self]?.player)
        let global = try #require(fixture.end.components[GlobalTransform.self])
        let skin = try #require(fixture.mesh.components[SkinnedMesh3DComponent.self])
        #expect((player.globalTransforms[2].origin - Vector3(0, 1.5, 0)).length < 0.004)
        #expect((global.matrix.origin - Vector3(10, 3, 0)).length < 0.008)
        #expect((skin.matrices[0].origin - player.globalTransforms[2].origin).length < 0.0001)
        #expect(player.rigDiagnostics.first?.status == .solved)
        #expect(player.time == 0)

        world.removeEntity(fixture.marker.id)
        await world.runScheduler(.postUpdate, deltaTime: 0)
        let missing = try #require(fixture.root.components[ModelAnimation3DComponent.self]?.player)
        #expect(missing.rigDiagnostics.first?.status == .invalidTarget)
        #expect(missing.poses == missing.basePoses)
    }

    private func makeInstance(world: World, namespace: String, withLOD: Bool) throws -> (root: Entity, end: Entity, mesh: Entity, marker: Entity) {
        let poses = [
            SkeletalJointPose(), SkeletalJointPose(translation: [1, 0, 0]),
            SkeletalJointPose(translation: [1, 0, 0]), SkeletalJointPose(),
        ]
        let parents: [Int?] = [nil, 0, 1, nil]
        let rig = try SkeletalRig(
            nodes: poses.indices.map {
                .init(parentIndex: parents[$0], restPose: poses[$0], restMatrix: poses[$0].matrix)
            }
        )
        var player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        try player.setPoseModifiers(
            [.init(id: "arm", kind: .twoBone, joints: ["node-0", "node-1", "node-2"], target: [2, 0, 0])],
            binding: AnimationRigBinding(rig: rig, sourceAsset: "Robot.glb")
        )
        var animation = ModelAnimation3DComponent(player: player)
        animation.modifierNamespace = namespace
        animation.modifierBindings = ["arm": .init(target: .init(entity: "target"))]
        if withLOD { animation.evaluationLOD = AnimationLOD3DSettings(offscreenRate: 1) }
        let root = world.spawn("Model") {
            Transform(scale: Vector3(2), position: [10, 0, 0]); animation
        }
        let first = world.spawn("Root") {
            Transform(); ModelNode3DComponent(modelRoot: root.id, nodeIndex: 0)
        }
        let middle = world.spawn("Middle") {
            Transform(position: [1, 0, 0]); ModelNode3DComponent(modelRoot: root.id, nodeIndex: 1)
        }
        let end = world.spawn("End") {
            Transform(position: [1, 0, 0]); ModelNode3DComponent(modelRoot: root.id, nodeIndex: 2)
        }
        root.addChild(first); first.addChild(middle); middle.addChild(end)
        let mesh = world.spawn("Mesh") {
            Transform()
            SkinnedMesh3DComponent(
                modelRoot: root.id,
                meshNodeIndex: 3,
                skin: .init(name: nil, joints: [2], skeletonRootIndex: nil, inverseBindMatrices: [.identity])
            )
        }
        root.addChild(mesh)
        let marker = world.spawn("Target") {
            Transform(position: [12, 2, 0]); AnimationSceneIdentity3D(namespace: namespace, id: "target")
        }
        return (root, end, mesh, marker)
    }
}
