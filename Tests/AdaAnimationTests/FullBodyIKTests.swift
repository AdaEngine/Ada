import AdaAnimation
import Math
import Testing

@Suite struct FullBodyIKTests {
    @Test func sharesUpperBodyMotionWhileBothFeetStayPlanted() throws {
        var player = try biped()
        let base = player.basePoses
        let origin = player.globalTransforms.map(\.origin)
        let hand = origin[4] + Vector3(0.22, 0.42, -0.08)
        try player.setRigGraph(makeGraph(for: player, hand: hand))

        #expect((player.globalTransforms[4].origin - hand).length < 0.008)
        #expect((player.globalTransforms[7].origin - origin[7]).length < 0.005)
        #expect((player.globalTransforms[10].origin - origin[10]).length < 0.005)
        #expect(player.poses[1].rotation.angle(to: base[1].rotation) > 0.05)
        #expect(player.poses.dropFirst().map(\.translation) == base.dropFirst().map(\.translation))
        #expect(player.poses.map(\.scale) == base.map(\.scale))
        #expect(player.basePoses == base)
        let solved = player.poses
        player.finalizePoseModifiers()
        #expect(player.poses == solved)
    }

    @Test func validatesTypedGraphAndKeepsTheLastValidProgram() throws {
        var player = try biped()
        let graph = makeGraph(for: player, hand: [2, 2.8, 0])
        let saved = try graph.encodedData()
        #expect(try AnimationRigGraph.decode(saved) == graph)
        try player.setRigGraph(graph)

        var broken = graph
        broken.wires[0].from = .controls
        #expect(AnimationRigGraph.invalidWireInputs(in: broken.wires) == [.solverPose])
        #expect(AnimationRigGraph.invalidWireInputs(in: Array(graph.wires.dropLast())) == [.outputPose])
        #expect(throws: AnimationRigGraphError.invalidGraph) { try player.setRigGraph(broken) }
        #expect(player.rigGraph == graph)

        var bypass = graph
        bypass.wires = [.init(from: .basePose, to: .outputPose)]
        #expect(AnimationRigGraph.invalidWireInputs(in: bypass.wires).isEmpty)
        try player.setRigGraph(bypass)
        #expect(player.poses == player.basePoses)
    }

    @Test func refusesAValidGraphThatExceedsTheSolverWorkBudget() throws {
        let nodes = (0..<32).map { index in
            let pose = SkeletalJointPose(translation: index == 0 ? .zero : [0, 1, 0])
            return SkeletalRig.Node(parentIndex: index == 0 ? nil : index - 1, restPose: pose, restMatrix: pose.matrix)
        }
        let rig = try SkeletalRig(nodes: nodes)
        var player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        let controls = (0..<12).map { AnimationRigGraph.Control(id: "goal-\($0)", name: "Goal \($0)") }
        let effectors = controls.enumerated().map { index, control in
            AnimationRigGraph.Effector(control: control.id, bone: "node-\(index + 20)", rotationWeight: 1)
        }
        let small = AnimationRigGraph(
            binding: .init(rig: rig, sourceAsset: "Biped.glb"),
            controls: controls,
            solver: .init(root: "node-0", effectors: Array(effectors.prefix(1)), iterations: 64)
        )
        try player.setRigGraph(small)
        var large = small
        large.solver.effectors = effectors
        #expect(throws: AnimationRigGraphError.limitExceeded) { try player.setRigGraph(large) }
        #expect(player.rigGraph == small)
    }

    private func biped() throws -> SkeletalAnimationPlayer {
        let positions: [Vector3] = [
            [0, 1.8, 0], [0, 0.55, 0], [0.32, 0.22, 0], [0.64, 0, 0], [0.60, -0.03, 0], [-0.23, -0.12, 0], [0, -0.74, 0.14], [0, -0.74, -0.14],
            [0.23, -0.12, 0], [0, -0.74, 0.14], [0, -0.74, -0.14],
        ]
        let parents: [Int?] = [nil, 0, 1, 2, 3, 0, 5, 6, 0, 8, 9]
        let nodes = zip(positions, parents).map { translation, parent in
            let pose = SkeletalJointPose(translation: translation)
            return SkeletalRig.Node(parentIndex: parent, restPose: pose, restMatrix: pose.matrix)
        }
        return try SkeletalAnimationPlayer(rig: SkeletalRig(nodes: nodes), clips: [])
    }

    private func makeGraph(for player: SkeletalAnimationPlayer, hand: Vector3) -> AnimationRigGraph {
        AnimationRigGraph(
            id: "test-rig",
            binding: AnimationRigBinding(rig: player.rig, sourceAsset: "Biped.glb"),
            controls: [
                .init(id: "hand", name: "Hand", target: .init(position: hand)),
                .init(id: "leftFoot", name: "Left Foot", target: .init(position: player.globalTransforms[7].origin)),
                .init(id: "rightFoot", name: "Right Foot", target: .init(position: player.globalTransforms[10].origin)),
            ],
            solver: .init(
                root: "node-0",
                effectors: [
                    .init(control: "hand", bone: "node-4"), .init(control: "leftFoot", bone: "node-7", rotationWeight: 1, pinned: true),
                    .init(control: "rightFoot", bone: "node-10", rotationWeight: 1, pinned: true),
                ],
                iterations: 40,
                positionTolerance: 0.002
            )
        )
    }
}
