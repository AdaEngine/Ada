import AdaAnimation
import Math
import Testing

@Suite struct FullBodyIKSingularTests {
    @Test(arguments: [false, true]) func unavailableGoalDoesNotValidateItsIndependentBranch(missing: Bool) throws {
        let locals: [Vector3] = [.zero, .zero, [1, 0, 0], [0, -1, 0], [0, -1, 0]]
        let parents: [Int?] = [nil, 0, 1, 0, 3]
        let rig = try SkeletalRig(
            nodes: zip(locals, parents).map { position, parent in
                let pose = SkeletalJointPose(translation: position)
                return .init(parentIndex: parent, restPose: pose, restMatrix: pose.matrix)
            }
        )
        let binding = AnimationRigBinding(rig: rig, sourceAsset: "Branches.glb")
        let target: Vector3 = [0, 1, 0]
        let graph = AnimationRigGraph(
            binding: binding,
            controls: [
                .init(id: "arm", name: "Arm", target: .init(position: target)), .init(id: "leg", name: "Leg", target: .init(position: [0, -2, 0])),
            ],
            solver: .init(
                root: "node-0",
                rootMode: .fixed,
                effectors: [.init(control: "arm", bone: "node-2"), .init(control: "leg", bone: "node-4", positionWeight: missing ? 1 : 0)]
            )
        )
        var player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        try player.setRigGraph(graph)
        var animation = player.basePoses
        animation[3].scale = [1, 2, 1]
        player.presentPose(from: animation, to: animation, amount: 1, finalizeModifiers: false)
        player.finalizePoseModifiers(rigInputs: missing ? ["leg": .init(target: nil)] : [:])

        #expect((player.globalTransforms[2].origin - target).length < 0.003)
        #expect(player.poses[3] == animation[3])
        #expect(player.rigDiagnostics.first { $0.id == "leg" }?.status == (missing ? .invalidTarget : .disabled))
    }

    @Test func compressesAnExactlyStraightLimbWithAFixedRoot() throws {
        let locals: [Vector3] = [.zero, .zero, [1, 0, 0], [1, 0, 0]]
        let nodes = locals.enumerated().map { index, translation in
            let pose = SkeletalJointPose(translation: translation)
            return SkeletalRig.Node(parentIndex: index == 0 ? nil : index - 1, restPose: pose, restMatrix: pose.matrix)
        }
        let rig = try SkeletalRig(nodes: nodes)
        let binding = AnimationRigBinding(rig: rig, sourceAsset: "Arm.glb")
        let target: Vector3 = [1.4, 0, 0]
        let graph = AnimationRigGraph(
            binding: binding,
            controls: [.init(id: "hand", name: "Hand", target: .init(position: target))],
            solver: .init(root: "node-0", rootMode: .fixed, effectors: [.init(control: "hand", bone: "node-3")], iterations: 48)
        )
        var player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        try player.setRigGraph(graph)
        #expect((player.globalTransforms[3].origin - target).length < 0.006)
        #expect(player.poses[0] == player.basePoses[0])
        #expect(player.poses.map(\.translation) == locals)
        let solved = player.poses
        player.finalizePoseModifiers()
        #expect(solved == player.poses)
    }
}
