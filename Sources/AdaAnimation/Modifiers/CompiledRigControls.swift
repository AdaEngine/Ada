import Math

/// Binds clip tracks once. Target sampling uses the playback clocks without sampling a second pose.
struct CompiledRigControls: Sendable {
    private struct Channels: Sendable {
        var position: Int?
        var rotation: Int?
    }

    private let controls: [AnimationRigGraph.Control]
    private let joints: [Int?]
    private let clipChannels: [[Channels]]
    private var graphSamples: [AnimationRigGraph.Target]
    private var transitionSource: [AnimationRigGraph.Target] = []
    var targets: [AnimationRigGraph.Target]

    init(definition: CompiledFullBodyRig, clips: [SkeletalAnimationClip]) throws(AnimationRigGraphError) {
        let graph = definition.graph
        controls = graph.controls
        let indices = Dictionary(uniqueKeysWithValues: graph.controls.enumerated().map { ($0.element.id, $0.offset) })
        var joints = [Int?](repeating: nil, count: graph.controls.count)
        for goal in definition.goals { joints[goal.control] = goal.joint }
        self.joints = joints
        var bindings: [[Channels]] = []
        for clip in clips {
            var channels = Array(repeating: Channels(), count: graph.controls.count)
            for (index, track) in clip.rigTracks.enumerated() {
                guard track.rigID == graph.id, let control = indices[track.controlID] else { throw .invalidControl(track.controlID) }
                if track.channel == .position { channels[control].position = index } else { channels[control].rotation = index }
            }
            bindings.append(channels)
        }
        clipChannels = bindings
        targets = graph.controls.map(\.target)
        graphSamples = Array(repeating: .init(), count: 256)
    }

    mutating func captureTransition() { transitionSource = targets }

    mutating func sample(time: Double, clipIndex: Int?, repeats: Bool, clips: [SkeletalAnimationClip], graph: CompiledAnimationGraph?, transition: Float?) {
        for control in controls.indices {
            let fallback = controls[control].target
            let target: AnimationRigGraph.Target
            if let graph {
                target = sampleGraph(control: control, fallback: fallback, graph: graph, time: time, clips: clips)
            } else if let clipIndex {
                let local = Self.localTime(time, duration: clips[clipIndex].duration, repeats: repeats)
                target = sampleClip(control: control, fallback: fallback, index: clipIndex, time: local, clips: clips)
            } else {
                target = fallback
            }
            if let transition, transitionSource.indices.contains(control) {
                targets[control] = Self.mix(transitionSource[control], target, amount: transition)
            } else {
                targets[control] = target
            }
        }
        if transition == nil { transitionSource.removeAll(keepingCapacity: true) }
    }

    private mutating func sampleGraph(
        control: Int,
        fallback: AnimationRigGraph.Target,
        graph: CompiledAnimationGraph,
        time: Double,
        clips: [SkeletalAnimationClip]
    ) -> AnimationRigGraph.Target {
        for index in graph.order {
            let node = graph.graph.nodes[index]
            if let clipIndex = graph.clipIndices[index] {
                let duration = clips[clipIndex].duration
                let clock = CompiledAnimationGraph.clipTime(time, node: node, duration: duration)
                let local = Self.localTime(clock, duration: duration, repeats: node.repeats)
                graphSamples[index] = sampleClip(control: control, fallback: fallback, index: clipIndex, time: local, clips: clips)
            } else if node.kind == .additive {
                let amount = min(1, edgeWeight(graph: graph, node: index, edge: 0, control: control))
                graphSamples[index] = Self.mix(fallback, graphSamples[graph.inputs[index][0]], amount: amount)
            } else {
                graphSamples[index] = blend(control: control, fallback: fallback, graph: graph, node: index)
            }
        }
        return graphSamples[graph.root]
    }

    private func blend(control: Int, fallback: AnimationRigGraph.Target, graph: CompiledAnimationGraph, node: Int) -> AnimationRigGraph.Target {
        let edges = graph.inputs[node].indices
        var total: Float = 0
        var reference: Quat?
        for edge in edges {
            let weight = edgeWeight(graph: graph, node: node, edge: edge, control: control)
            total += weight
            if weight > 0, reference == nil { reference = graphSamples[graph.inputs[node][edge]].rotation }
        }
        guard let reference else {
            return fallback
        }
        let restWeight = max(0, 1 - total)
        var position = fallback.position * restWeight
        var rotation = Self.rotationVector(fallback.rotation, reference: reference) * restWeight
        for edge in edges {
            let weight = edgeWeight(graph: graph, node: node, edge: edge, control: control)
            let target = graphSamples[graph.inputs[node][edge]]
            position += target.position * weight
            rotation += Self.rotationVector(target.rotation, reference: reference) * weight
        }
        let quaternion = Quat(x: rotation.x, y: rotation.y, z: rotation.z, w: rotation.w)
        return .init(position: position / max(1, total), rotation: quaternion.squaredLength > 1e-6 ? quaternion.normalized : reference)
    }

    private func edgeWeight(graph: CompiledAnimationGraph, node: Int, edge: Int, control: Int) -> Float {
        let mask = joints[control].map { graph.masks[node][edge][$0] } ?? 1
        return graph.graph.nodes[node].inputs[edge].weight * mask
    }

    private func sampleClip(control: Int, fallback: AnimationRigGraph.Target, index: Int, time: Double, clips: [SkeletalAnimationClip])
        -> AnimationRigGraph.Target {
        let channels = clipChannels[index][control]
        let tracks = clips[index].rigTracks
        let position = channels.position.map { tracks[$0].sampler.sample(at: time).xyz } ?? fallback.position
        let rotation =
            channels.rotation.map { index in
                let value = tracks[index].sampler.sample(at: time)
                return Quat(x: value.x, y: value.y, z: value.z, w: value.w)
            } ?? fallback.rotation
        return .init(position: position, rotation: rotation)
    }

    private static func localTime(_ time: Double, duration: Double, repeats: Bool) -> Double {
        guard repeats else {
            return min(max(time, 0), duration)
        }
        let remainder = duration > 0 ? time.truncatingRemainder(dividingBy: duration) : 0
        return remainder < 0 ? remainder + duration : remainder
    }

    private static func mix(_ from: AnimationRigGraph.Target, _ to: AnimationRigGraph.Target, amount: Float) -> AnimationRigGraph.Target {
        .init(position: from.position + (to.position - from.position) * amount, rotation: slerpQuat(from.rotation, to.rotation, t: amount))
    }

    private static func rotationVector(_ rotation: Quat, reference: Quat) -> Vector4 {
        Vector4(rotation.x, rotation.y, rotation.z, rotation.w) * (rotation.dot(reference) < 0 ? -1 : 1)
    }
}
