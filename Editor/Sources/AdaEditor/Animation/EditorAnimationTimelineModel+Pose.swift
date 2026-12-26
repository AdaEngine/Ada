@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

extension EditorAnimationTimelineModel {
    private func currentPose(in library: AnimationLibrary, clip: AnimationLibraryClip) -> SkeletalAnimationPlayer? {
        guard let preview = workspace?.preview else {
            return try? library.sample(clipID: clip.id, at: time)
        }
        return preview.capturedAnimationPlayer() ?? (try? preview.sampleClip(clip, in: library, at: time))
    }

    func sampledValues(_ channel: AnimationLibraryTrack.Channel, nodeID: String? = nil) -> [Float] {
        guard let library, let clip, let id = nodeID ?? selectedNode?.id,
              let index = library.binding.nodes.firstIndex(where: { $0.id == id }) else { return [] }
        if let draft = poseValues[id + ":" + channel.rawValue] {
            return draft
        }
        guard let sampled = currentPose(in: library, clip: clip),
              sampled.poses.indices.contains(index) else { return [] }
        return components(of: sampled, index: index, channel: channel)
    }

    /// Compare all axes in one pass over the binding. Resolve the player only
    /// once, even when a detached preview needs to sample a library itself.
    func hasMixedPose(_ channel: AnimationLibraryTrack.Channel, excluding edited: Set<Int>, euler: Bool) -> Bool {
        guard selectedNodes.count > 1, let library, let clip else {
            return false
        }
        let player = currentPose(in: library, clip: clip)
        var first: [Float]?
        for (index, node) in library.binding.nodes.enumerated() where selectedNodes.contains(node.id) {
            let values: [Float]
            if let draft = poseValues[node.id + ":" + channel.rawValue] {
                values = draft
            } else if let player, player.poses.indices.contains(index) {
                values = components(of: player, index: index, channel: channel)
            } else {
                continue
            }
            let axes = channel == .rotation && euler ? Self.eulerDegrees(values) : values
            guard !axes.isEmpty else { continue }
            if let first {
                for axis in axes.indices where first.indices.contains(axis) && !edited.contains(axis) {
                    if abs(axes[axis] - first[axis]) > 0.000001 {
                        return true
                    }
                }
            } else {
                first = axes
            }
        }
        return false
    }

    func components(of player: borrowing SkeletalAnimationPlayer, index: Int, channel: AnimationLibraryTrack.Channel) -> [Float] {
        let pose = player.poses[index]
        switch channel {
        case .translation: return [pose.translation.x, pose.translation.y, pose.translation.z]
        case .rotation: return [pose.rotation.x, pose.rotation.y, pose.rotation.z, pose.rotation.w]
        case .scale: return [pose.scale.x, pose.scale.y, pose.scale.z]
        case .weights: return []
        }
    }

    /// Inverse of Math.Quat.euler's existing Y, X, Z argument convention.
    static func eulerDegrees(_ values: [Float]) -> [Float] {
        guard values.count == 4 else {
            return []
        }
        let length: Double = values.reduce(0.0) { $0 + Double($1) * Double($1) }.squareRoot()
        guard length > 0, length.isFinite else {
            return []
        }
        let x = Double(values[0]) / length, y = Double(values[1]) / length
        let z = Double(values[2]) / length, w = Double(values[3]) / length
        let r00 = 1 - 2 * (y * y + z * z), r01 = 2 * (x * y - w * z)
        let r02 = 2 * (x * z + w * y), r12 = 2 * (y * z - w * x), r22 = 1 - 2 * (x * x + y * y)
        let cosine = (r00 * r00 + r01 * r01).squareRoot()
        let b = Foundation.atan2(r02, cosine)
        let a = cosine > 0.000001 ? Foundation.atan2(-r12, r22) : 2 * Foundation.atan2(x, w)
        let c = cosine > 0.000001 ? Foundation.atan2(-r01, r00) : 0
        return [b, a, c].map { Float($0 * 180 / .pi) }
    }

    func requirePoseTarget() throws {
        guard let poseIdentity else {
            return
        }
        guard poseIdentity.library == library?.id, poseIdentity.clip == clip?.id,
              abs(poseIdentity.time - time) < 0.0000001,
              poseIdentity.revision == workspace?.library?.revision else {
            throw AnimationAuthoringError(.conflict, itemID: "pose", message: L10n.tr("Insert or discard the unkeyed pose first."))
        }
    }

    func setPose(_ channel: AnimationLibraryTrack.Channel, values: [Float], components: Set<Int>? = nil, euler: Bool = false) throws {
        guard isEditable, !selectedNodes.isEmpty, let workspace, let library, let clip else {
            return
        }
        guard !workspace.isWorking, !workspace.isChangingLibrary else {
            throw AnimationAuthoringError(.conflict, itemID: "pose", message: L10n.tr("Wait for the current animation operation to finish."))
        }
        try requirePoseTarget()
        let clock = time
        let sampled = try workspace.preview.sampleClip(clip, in: library, at: clock)
        let displayed = workspace.preview.capturedAnimationPlayer() ?? sampled
        var proposed = poseValues
        var edited = false
        for (index, node) in library.binding.nodes.enumerated() where selectedNodes.contains(node.id) {
            guard node.restTranslation != nil, displayed.poses.indices.contains(index) else { continue }
            let key = node.id + ":" + channel.rawValue
            var result = proposed[key] ?? self.components(of: displayed, index: index, channel: channel)
            if euler { result = Self.eulerDegrees(result) }
            guard !result.isEmpty, result.count == values.count else { continue }
            for axis in result.indices where components == nil || components?.contains(axis) == true { result[axis] = values[axis] }
            if euler {
                let rotation = Quat.euler(Vector3(result[0], result[1], result[2]) * (Float.pi / 180)).normalized
                result = [rotation.x, rotation.y, rotation.z, rotation.w]
            }
            proposed[key] = result
            edited = true
        }
        guard edited else {
            return
        }
        let pose = try previewClip(sampled, in: library, values: proposed)
        try workspace.preview.presentPose(pose, in: library, at: clock)
        poseValues = proposed
        if poseRevision == nil { poseRevision = workspace.library?.revision }
        if poseIdentity == nil { poseIdentity = .init(library: library.id, clip: clip.id, time: clock, revision: workspace.library?.revision ?? "") }
        if autoKey { try insertKeys(channels: [channel]) }
    }

    private func previewClip(
        _ player: borrowing SkeletalAnimationPlayer,
        in library: AnimationLibrary,
        values: [String: [Float]]
    ) throws -> SkeletalAnimationClip {
        func vector(_ raw: [Float]?, default fallback: Vector4, width: Int = 3) throws -> Vector4 {
            guard let raw else {
                return fallback
            }
            guard raw.count == width else { throw SkeletalAnimationError.invalidTrack }
            return Vector4(raw[0], raw[1], raw[2], width == 4 ? raw[3] : 0)
        }

        var tracks: [SkeletalAnimationTrack] = []
        var morphTracks: [MorphWeightsTrack] = []
        tracks.reserveCapacity(player.poses.count * 3)
        let origin = [0.0]
        for (index, node) in library.binding.nodes.enumerated() {
            if node.restTranslation != nil {
                let pose = player.poses[index]
                let position = try vector(values[node.id + ":translation"], default: Vector4(pose.translation.x, pose.translation.y, pose.translation.z, 0))
                let rotation = try vector(values[node.id + ":rotation"], default: Vector4(pose.rotation.x, pose.rotation.y, pose.rotation.z, pose.rotation.w), width: 4)
                let scale = try vector(values[node.id + ":scale"], default: Vector4(pose.scale.x, pose.scale.y, pose.scale.z, 0))
                tracks.append(try .init(nodeIndex: index, path: .translation, interpolation: .linear, times: origin, values: [position]))
                tracks.append(try .init(nodeIndex: index, path: .rotation, interpolation: .linear, times: origin, values: [rotation]))
                tracks.append(try .init(nodeIndex: index, path: .scale, interpolation: .linear, times: origin, values: [scale]))
            }
            let weights = player.morphWeights[index]
            if !weights.isEmpty {
                morphTracks.append(try .init(nodeIndex: index, interpolation: .linear, times: origin, targetCount: weights.count, values: weights))
            }
        }
        return try SkeletalAnimationClip(
            name: library.runtimeName(for: UUID().uuidString),
            tracks: tracks,
            morphTracks: morphTracks,
            duration: max(0.001, duration)
        )
    }
}
