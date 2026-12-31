import Foundation
import Math

/// Instance-owned playback and pose buffers. The rig and clips can be shared by value.
public struct SkeletalAnimationPlayer: Sendable {
    /// Identifies this playback instance even when its pose generation restarts.
    public let instanceID = UUID()
    public let rig: SkeletalRig
    public let clips: [SkeletalAnimationClip]
    public private(set) var clipIndex: Int?
    public private(set) var time: Double = 0
    /// Changes whenever evaluated or interpolated pose matrices change.
    public private(set) var poseGeneration: UInt64 = 0
    public var speed: Double = 1
    public var isPlaying = false
    public var repeats = true
    public private(set) var poses: [SkeletalJointPose]
    /// Animation/graph/LOD output before procedural constraints. Never contains IK corrections.
    public private(set) var basePoses: [SkeletalJointPose]
    public private(set) var basePoseGeneration: UInt64 = 0
    public private(set) var modifierDiagnostics: [AnimationPoseModifierDiagnostic] = []
    private var poseModifierState: CompiledPoseModifiers?
    private var rigState: FullBodyIKSolver?
    private var rigControls: CompiledRigControls?
    public var rigGraph: AnimationRigGraph? { rigState?.definition.graph }
    public var hasActiveRigGraph: Bool { rigState.map { !$0.definition.bypassed && !$0.definition.goals.isEmpty } ?? false }
    public private(set) var rigDiagnostics: [AnimationRigDiagnostic] = []
    /// Clips whose control tracks only apply as a base contribution, since additive overlays do not add rig targets.
    public private(set) var ignoredAdditiveRigClips: [String] = []
    private var controlOverrides: [String: AnimationRigControlInput] = [:]
    public var poseModifiers: [AnimationPoseModifier] { poseModifierState?.entries.map(\.configuration) ?? [] }
    /// Enabled constraints require finalization even when base animation sampling is skipped.
    public var hasActivePoseModifiers: Bool { poseModifierState?.entries.contains(where: { $0.configuration.enabled }) ?? false }
    public private(set) var localTransforms: [Transform3D]
    public private(set) var globalTransforms: [Transform3D]
    /// Morph target weights by rig node: the weights of the mesh on that node, or an empty array for a node without morph targets.
    public private(set) var morphWeights: [[Float]]
    /// The rig nodes whose morph weights any clip animates. Other nodes keep whatever weights their entity was given.
    public let animatedMorphNodes: Set<Int>
    private var transitionSource: [SkeletalJointPose] = []
    private var transitionMorphSource: [[Float]] = []
    private var transitionDuration: Double = 0
    private var transitionTime: Double = 0
    private var graphState: CompiledAnimationGraph?
    private var pendingGraphEvents: [AnimationGraphEvent] = []
    package var hasPendingGraphEvents: Bool { !pendingGraphEvents.isEmpty }
    /// Occurrences omitted when a frame or undrained queue exceeds the 1,024-event budget.
    public private(set) var droppedGraphEventCount = 0
    public var graph: AnimationGraph? { graphState?.graph }

    public init(rig: SkeletalRig, clips: [SkeletalAnimationClip]) throws(SkeletalAnimationError) {
        guard
            clips.allSatisfy({ clip in
                clip.tracks.allSatisfy { rig.nodes.indices.contains($0.nodeIndex) && rig.nodes[$0.nodeIndex].restPose != nil }
                    // A weights track must address a node whose mesh has exactly that many targets.
                    && clip.morphTracks.allSatisfy { rig.nodes.indices.contains($0.nodeIndex) && rig.nodes[$0.nodeIndex].morphRestWeights?.count == $0.targetCount }
            })
        else { throw .invalidTrack }
        self.rig = rig
        self.clips = clips
        self.poses = rig.nodes.map { $0.restPose ?? SkeletalJointPose() }
        self.basePoses = self.poses
        self.localTransforms = rig.nodes.map(\.restMatrix)
        self.globalTransforms = Array(repeating: .identity, count: rig.nodes.count)
        self.morphWeights = rig.nodes.map { $0.morphRestWeights ?? [] }
        self.animatedMorphNodes = Set(clips.flatMap { $0.morphTracks.map(\.nodeIndex) })
        evaluate()
    }

    /// Starts a named clip, optionally fading from the current pose.
    public mutating func play(_ name: String, transitionDuration: Double = 0.15) throws(SkeletalAnimationError) {
        try play(name, transitionDuration: transitionDuration, startTime: 0)
    }

    /// Starts at a clip-local time without cancelling the fade. Useful for matching walk/run phases.
    /// Non-finite start times are treated as zero; looping and clamping follow `repeats`.
    public mutating func play(_ name: String, transitionDuration: Double = 0.15, startTime: Double) throws(SkeletalAnimationError) {
        guard let index = clips.firstIndex(where: { $0.name == name }) else { throw .unknownClip(name) }
        captureRigTransition()
        graphState = nil
        ignoredAdditiveRigClips.removeAll()
        pendingGraphEvents.removeAll(keepingCapacity: true)
        self.transitionSource = basePoses
        self.transitionMorphSource = morphWeights
        self.transitionDuration = transitionDuration.isFinite ? max(0, transitionDuration) : 0
        self.transitionTime = 0
        self.clipIndex = index
        self.time = startTime.isFinite ? startTime : 0
        self.isPlaying = true
        evaluate()
    }

    /// Seeks within the selected clip; a seek cancels a pending transition.
    public mutating func seek(to time: Double) {
        guard time.isFinite else {
            return
        }
        self.time = time
        pendingGraphEvents.removeAll(keepingCapacity: true)
        transitionDuration = 0
        evaluate()
    }

    public mutating func advance(by deltaTime: Double) { advance(by: deltaTime, evaluatePose: true) }

    /// Advances playback and transitions independently from the visual pose sampling rate.
    public mutating func advance(by deltaTime: Double, evaluatePose: Bool, finalizeModifiers: Bool = true) {
        if advanceClock(by: deltaTime), evaluatePose {
            evaluate(finalizeModifiers: finalizeModifiers)
        }
    }

    /// Samples and solves the scene-bound pose together. Pausing the clock still allows external targets to move.
    package mutating func advance(
        by deltaTime: Double,
        modifierInputs: [String: AnimationPoseModifierInput],
        rigInputs: [String: AnimationRigControlInput]
    ) {
        if advanceClock(by: deltaTime) {
            evaluate(modifierInputs: modifierInputs, rigInputs: rigInputs)
        } else {
            finalizePoseModifiers(inputs: modifierInputs, rigInputs: rigInputs)
        }
    }

    private mutating func advanceClock(by deltaTime: Double) -> Bool {
        guard isPlaying, deltaTime.isFinite, deltaTime >= 0, speed.isFinite else {
            return false
        }
        let nextTime = time + deltaTime * speed
        guard nextTime.isFinite else {
            return false
        }
        let previousTime = time
        time = nextTime
        transitionTime += deltaTime
        if let graphState, !graphState.loops {
            time = min(max(time, 0), graphState.duration)
            if speed >= 0 && time >= graphState.duration || speed < 0 && time <= 0 {
                isPlaying = transitionTime < transitionDuration
            }
        } else if let clipIndex, !repeats {
            let duration = clips[clipIndex].duration
            if speed >= 0 && time >= duration || speed < 0 && time <= 0 {
                time = min(max(time, 0), duration)
                isPlaying = transitionTime < transitionDuration
            }
        }
        let graphTime = time
        let graphClips = clips
        let eventCapacity = 1_024 - pendingGraphEvents.count
        if let crossings = graphState?.events(from: previousTime, to: graphTime, clips: graphClips, capacity: eventCapacity) {
            pendingGraphEvents.append(contentsOf: crossings.events)
            droppedGraphEventCount += min(Int.max / 2 - droppedGraphEventCount, crossings.dropped)
        }
        return true
    }

    /// Installs a validated graph atomically. Invalid edits leave current playback unchanged.
    public mutating func play(_ graph: AnimationGraph, transitionDuration: Double = 0.15) throws(AnimationGraphError) {
        let compiled = try CompiledAnimationGraph(graph: graph, rig: rig, clips: clips)
        captureRigTransition()
        graphState = compiled
        ignoredAdditiveRigClips = rigState == nil ? [] : compiled.ignoredRigOverlays(clips: clips)
        clipIndex = nil
        transitionSource = basePoses
        transitionMorphSource = morphWeights
        self.transitionDuration = transitionDuration.isFinite ? max(0, transitionDuration) : 0
        transitionTime = 0
        time = 0
        isPlaying = true
        pendingGraphEvents.removeAll(keepingCapacity: true)
        droppedGraphEventCount = 0
        evaluate()
    }

    /// Changes a blend/layer weight without restarting clocks or allocating a new graph.
    public mutating func setGraphWeight(_ weight: Float, node: String, input: Int) throws(AnimationGraphError) {
        guard weight.isFinite, (0...1_000).contains(weight) else { throw .invalidWeight }
        guard let index = graphState?.graph.nodes.firstIndex(where: { $0.id == node }),
            graphState?.graph.nodes[index].inputs.indices.contains(input) == true
        else { throw .invalidNode(node) }
        graphState?.graph.nodes[index].inputs[input].weight = weight
        evaluate()
    }

    /// Drains gameplay markers once. Pause, seek and visual-only sampling never emit crossings.
    public mutating func drainGraphEvents() -> [AnimationGraphEvent] {
        let events = pendingGraphEvents
        pendingGraphEvents.removeAll(keepingCapacity: true)
        return events
    }

    /// Evaluates the current playback clock without advancing gameplay time.
    public mutating func sampleCurrentPose(finalizeModifiers: Bool = true) { evaluate(finalizeModifiers: finalizeModifiers) }

    /// Installs an ordered stack atomically. Rejected configurations preserve the previous stack and pose.
    public mutating func setPoseModifiers(_ modifiers: [AnimationPoseModifier], binding: AnimationRigBinding) throws(AnimationPoseModifierError) {
        let compiled = try CompiledPoseModifiers(modifiers, rig: rig, binding: binding)
        poseModifierState = compiled
        finalizePoseModifiers()
    }

    /// Installs a rig atomically and evaluates it against the current presented pose.
    public mutating func setRigGraph(_ graph: AnimationRigGraph?) throws {
        let compiled = try graph.map { try CompiledFullBodyRig(graph: $0, rig: rig) }
        let controls = try compiled.map { try CompiledRigControls(definition: $0, clips: clips) }
        rigState = compiled.map(FullBodyIKSolver.init)
        rigControls = controls
        ignoredAdditiveRigClips = graph == nil ? [] : graphState?.ignoredRigOverlays(clips: clips) ?? []
        controlOverrides.removeAll()
        rigDiagnostics.removeAll()
        finalizePoseModifiers()
    }

    /// A game or preview can update one playback instance without modifying the rig resource.
    public mutating func setRigControl(_ id: String, input: AnimationRigControlInput?) throws(AnimationRigGraphError) {
        guard rigGraph?.controls.contains(where: { $0.id == id }) == true else { throw .invalidControl(id) }
        controlOverrides[id] = input
        finalizePoseModifiers()
    }

    /// The animated target used by editor handles, including an active instance override.
    public func rigControlTarget(_ id: String) -> AnimationRigGraph.Target? {
        if let override = controlOverrides[id] {
            return override.target
        }
        guard let index = rigGraph?.controls.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return rigControls?.targets[index]
    }

    /// Rebuilds the final pose from the unchanged presented animation pose.
    /// Call after updating model-space targets, including while playback is paused.
    public mutating func finalizePoseModifiers(inputs: [String: AnimationPoseModifierInput] = [:], rigInputs: [String: AnimationRigControlInput] = [:]) {
        for index in poses.indices { poses[index] = basePoses[index] }
        applyPoseModifiers(inputs: inputs, rigInputs: rigInputs)
    }

    private mutating func applyPoseModifiers(
        inputs: [String: AnimationPoseModifierInput],
        rigInputs: [String: AnimationRigControlInput]
    ) {
        rebuildTransforms()
        let rig = self.rig
        poseModifierState?.apply(
            rig: rig,
            inputs: inputs,
            poses: &poses,
            locals: &localTransforms,
            globals: &globalTransforms,
            diagnostics: &modifierDiagnostics
        )
        sampleRigControls()
        if let sampled = rigControls?.targets {
            let controls = rigInputs.isEmpty ? controlOverrides : controlOverrides.merging(rigInputs) { _, scene in scene }
            rigState?.apply(
                rig: rig,
                sampled: sampled,
                inputs: controls,
                poses: &poses,
                locals: &localTransforms,
                globals: &globalTransforms,
                diagnostics: &rigDiagnostics
            )
        }
    }

    private mutating func sampleRigControls() {
        let amount = transitionDuration > 0 && transitionTime < transitionDuration ? Float(transitionTime / transitionDuration) : nil
        let (time, clipIndex, repeats, clips, graph) = (self.time, self.clipIndex, self.repeats, self.clips, graphState)
        rigControls?.sample(time: time, clipIndex: clipIndex, repeats: repeats, clips: clips, graph: graph, transition: amount)
    }

    private mutating func captureRigTransition() {
        sampleRigControls()
        rigControls?.captureTransition()
    }

    /// Interpolates visual poses; playback/transition clocks remain unchanged.
    public mutating func presentPose(from source: [SkeletalJointPose], to target: [SkeletalJointPose], amount: Float, finalizeModifiers: Bool = true) {
        guard source.count == poses.count, target.count == poses.count else {
            return
        }
        let t = amount.isFinite ? min(max(amount, 0), 1) : 1
        for index in poses.indices {
            poses[index].translation = source[index].translation + (target[index].translation - source[index].translation) * t
            poses[index].scale = source[index].scale + (target[index].scale - source[index].scale) * t
            poses[index].rotation = slerpQuat(source[index].rotation, target[index].rotation, t: t)
        }
        captureBasePose(finalizeModifiers: finalizeModifiers)
    }

    private mutating func evaluate(
        finalizeModifiers: Bool = true,
        modifierInputs: [String: AnimationPoseModifierInput] = [:],
        rigInputs: [String: AnimationRigControlInput] = [:]
    ) {
        for index in rig.nodes.indices {
            poses[index] = rig.nodes[index].restPose ?? SkeletalJointPose()
            if let rest = rig.nodes[index].morphRestWeights {
                // Element-wise, so the buffer is reused rather than reallocated every frame.
                for target in rest.indices { morphWeights[index][target] = rest[target] }
            }
        }
        if graphState != nil {
            let graphTime = time
            let graphClips = clips
            graphState?.evaluate(time: graphTime, clips: graphClips)
            if let root = graphState?.root {
                for index in poses.indices { poses[index] = graphState?.poses[root][index] ?? poses[index] }
                for index in morphWeights.indices where !morphWeights[index].isEmpty {
                    morphWeights[index] = graphState?.morph[root][index] ?? morphWeights[index]
                }
            }
        } else if let clipIndex {
            let clip = clips[clipIndex]
            let remainder = clip.duration > 0 ? time.truncatingRemainder(dividingBy: clip.duration) : 0
            let localTime = repeats ? (remainder < 0 ? remainder + clip.duration : remainder) : min(max(time, 0), clip.duration)
            for track in clip.tracks {
                let value = track.sample(at: localTime)
                switch track.path {
                case .translation: poses[track.nodeIndex].translation = value.xyz
                case .rotation: poses[track.nodeIndex].rotation = Quat(x: value.x, y: value.y, z: value.z, w: value.w)
                case .scale: poses[track.nodeIndex].scale = value.xyz
                }
            }
            for track in clip.morphTracks {
                track.sample(at: localTime, into: &morphWeights[track.nodeIndex])
            }
        }
        if transitionDuration > 0 && transitionTime < transitionDuration {
            let amount = Float(transitionTime / transitionDuration)
            for index in poses.indices where rig.nodes[index].restPose != nil {
                let source = transitionSource[index]
                poses[index].translation = source.translation + (poses[index].translation - source.translation) * amount
                poses[index].scale = source.scale + (poses[index].scale - source.scale) * amount
                poses[index].rotation = slerpQuat(source.rotation, poses[index].rotation, t: amount)
            }
            for index in morphWeights.indices where transitionMorphSource.indices.contains(index) && transitionMorphSource[index].count == morphWeights[index].count {
                for target in morphWeights[index].indices {
                    let from = transitionMorphSource[index][target]
                    morphWeights[index][target] = from + (morphWeights[index][target] - from) * amount
                }
            }
        } else {
            transitionSource.removeAll(keepingCapacity: true)
            transitionMorphSource.removeAll(keepingCapacity: true)
            transitionDuration = 0
        }
        captureBasePose(finalizeModifiers: finalizeModifiers, modifierInputs: modifierInputs, rigInputs: rigInputs)
    }

    private mutating func captureBasePose(
        finalizeModifiers: Bool,
        modifierInputs: [String: AnimationPoseModifierInput] = [:],
        rigInputs: [String: AnimationRigControlInput] = [:]
    ) {
        for index in poses.indices { basePoses[index] = poses[index] }
        basePoseGeneration &+= 1
        if finalizeModifiers {
            // Sampling just produced this base pose. Only re-solving a presented
            // pose (for example, on pause) needs to restore the saved copy.
            applyPoseModifiers(inputs: modifierInputs, rigInputs: rigInputs)
        } else {
            rebuildTransforms()
        }
    }

    private mutating func rebuildTransforms() {
        poseGeneration &+= 1
        for index in rig.evaluationOrder {
            let node = rig.nodes[index]
            localTransforms[index] = node.restPose == nil ? node.restMatrix : poses[index].matrix
            if let parent = node.parentIndex {
                globalTransforms[index] = globalTransforms[parent] * localTransforms[index]
            } else {
                globalTransforms[index] = localTransforms[index]
            }
        }
    }
}
