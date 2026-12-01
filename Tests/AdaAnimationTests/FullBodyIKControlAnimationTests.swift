import AdaAnimation
import Math
import Testing

@Suite struct FullBodyIKControlAnimationTests {
    @Test func controlKeysFollowClipTimeAndInstanceOverrides() throws {
        let (rig, graph, library) = try fixture()
        let decoded = try AnimationLibrary.decode(library.encodedData())
        #expect(decoded.version == 3)
        #expect(decoded == library)
        var player = try SkeletalAnimationPlayer(rig: rig, clips: decoded.compiledClips(for: rig))
        try player.setRigGraph(graph)
        player.repeats = false
        try player.play(decoded.runtimeName(for: "reach"), transitionDuration: 0)
        player.isPlaying = false
        player.seek(to: 0.5)
        let target = try #require(player.rigControlTarget("hand"))
        #expect(target.position == Vector3(0.5, 0.5, 0))
        #expect(abs(target.rotation.angle(to: .identity) - .pi / 4) < 0.001)
        try player.setRigControl("hand", input: .init(target: .init(position: [0, 1, 0])))
        #expect((player.globalTransforms[1].origin - Vector3(0, 1, 0)).length < 0.004)
        player.finalizePoseModifiers(rigInputs: ["hand": .init(target: nil)])
        #expect(player.rigDiagnostics.first?.status == .invalidTarget)
        #expect(player.poses == player.basePoses)
        #expect(player.time == 0.5)
        try player.setRigControl("hand", input: nil)
        #expect(player.rigControlTarget("hand") == target)
    }

    @Test func graphMasksAndAdditiveInputsResolveControlsOnTheBaseClock() throws {
        let (rig, graph, library) = try fixture()
        var player = try SkeletalAnimationPlayer(rig: rig, clips: library.compiledClips(for: rig))
        try player.setRigGraph(graph)
        let leaves: [AnimationGraph.Node] = [
            .init(id: "reach", clip: library.runtimeName(for: "reach"), repeats: false),
            .init(id: "idle", clip: library.runtimeName(for: "idle"), repeats: false),
        ]
        let mask = AnimationGraph.Mask(defaultWeight: 0, joints: [.init(nodeIndex: 1, weight: 1)])
        try player.play(
            .init(
                root: "base",
                nodes: leaves + [
                    .init(id: "base", kind: .blend, inputs: [.init(node: "reach", weight: 0.25, mask: mask), .init(node: "idle", weight: 0.75)])
                ]
            ),
            transitionDuration: 0
        )
        player.seek(to: 1)
        #expect(player.rigControlTarget("hand")?.position == Vector3(0.75, 0.25, 0))
        try player.play(
            .init(root: "base", nodes: leaves + [.init(id: "base", kind: .additive, inputs: [.init(node: "idle"), .init(node: "reach")])]),
            transitionDuration: 0
        )
        player.seek(to: 1)
        #expect(player.rigControlTarget("hand")?.position == Vector3(1, 0, 0))
        #expect(player.ignoredAdditiveRigClips == [library.runtimeName(for: "reach")])
    }

    @Test func loopingAndCrossfadesKeepControlTargetsOnThePlaybackClock() throws {
        let (rig, graph, library) = try fixture()
        var player = try SkeletalAnimationPlayer(rig: rig, clips: library.compiledClips(for: rig))
        try player.setRigGraph(graph)
        player.repeats = true
        try player.play(library.runtimeName(for: "reach"), transitionDuration: 0)
        player.advance(by: 1.25)
        #expect(player.rigControlTarget("hand")?.position == Vector3(0.75, 0.25, 0))

        try player.play(library.runtimeName(for: "idle"), transitionDuration: 1)
        #expect(player.rigControlTarget("hand")?.position == Vector3(0.75, 0.25, 0))
        player.advance(by: 0.5)
        #expect(player.rigControlTarget("hand")?.position == Vector3(0.875, 0.125, 0))
        player.advance(by: 0.5)
        #expect(player.rigControlTarget("hand")?.position == Vector3(1, 0, 0))
    }

    @Test func keyingOnlyPositionPreservesAnExistingRotationKey() throws {
        let (_, graph, library) = try fixture()
        let clip = try #require(library.clips.first { $0.id == "reach" })
        let rotation = try #require(clip.rigTracks?.first { $0.channel == .rotation })
        let tracks = clip.rigTracksByKeying(
            rigID: graph.id, controlID: "hand", target: .init(position: [0, 0, 1]), at: 1, channels: [.position]
        )
        #expect(tracks.first { $0.channel == .rotation } == rotation)
        #expect(tracks.first { $0.channel == .position }?.keys.last?.value == [0, 0, 1])
    }

    @Test func extractingCompiledClipPreservesRigControlKeys() throws {
        let (rig, graph, library) = try fixture()
        let compiled = try #require(library.compiledClips(for: rig).first { $0.name == library.runtimeName(for: "reach") })
        var extracted = AnimationLibrary(binding: library.binding)
        try extracted.extract(compiled, rig: rig, id: "copy")
        #expect(extracted.version == 3)
        var player = try extracted.sample(clipID: "copy", at: 0.5)
        try player.setRigGraph(graph)
        #expect(player.rigControlTarget("hand")?.position == Vector3(0.5, 0.5, 0))
    }

    private func fixture() throws -> (SkeletalRig, AnimationRigGraph, AnimationLibrary) {
        let root = SkeletalJointPose()
        let hand = SkeletalJointPose(translation: [1, 0, 0])
        let rig = try SkeletalRig(nodes: [
            .init(parentIndex: nil, restPose: root, restMatrix: root.matrix), .init(parentIndex: 0, restPose: hand, restMatrix: hand.matrix),
        ])
        let binding = AnimationRigBinding(rig: rig, sourceAsset: "Arm.glb")
        let graph = AnimationRigGraph(
            id: "arm",
            binding: binding,
            controls: [.init(id: "hand", name: "Hand", target: .init(position: [1, 0, 0]))],
            solver: .init(root: "node-0", effectors: [.init(control: "hand", bone: "node-1", rotationWeight: 1)])
        )
        var clip = AnimationLibraryClip(id: "reach", name: "Reach", duration: 1, repeats: false)
        clip.rigTracks = clip.rigTracksByKeying(rigID: graph.id, controlID: "hand", target: .init(position: [1, 0, 0]), at: 0)
        clip.rigTracks = clip.rigTracksByKeying(
            rigID: graph.id,
            controlID: "hand",
            target: .init(position: [0, 1, 0], rotation: .init(axis: [0, 0, 1], angle: .pi / 2)),
            at: 1
        )
        var library = AnimationLibrary(id: "moves", binding: binding, clips: [.init(id: "idle", name: "Idle", duration: 1)])
        try library.apply([.init(kind: .createClip, clip: clip)])
        return (rig, graph, library)
    }
}
