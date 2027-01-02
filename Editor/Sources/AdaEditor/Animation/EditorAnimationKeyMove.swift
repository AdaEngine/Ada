import AdaEngine

/// Atomic retiming of existing keys in a validated, editable document.
/// A gesture cannot introduce nodes, change values or increase the key count.
struct EditorAnimationKeyMove {
    private struct Target: Hashable {
        let node: String
        let channel: String
    }

    private struct Change {
        let index: Int
        let time: Double
    }

    let original: AnimationLibrary
    let updated: AnimationLibrary
    private let clipIndex: Int
    private let updates: [Target: [Change]]

    @MainActor
    init(
        in document: EditorAnimationLibraryDocument,
        clipID: String,
        selection: [String: Set<String>],
        offset: Double
    ) throws {
        original = document.library
        guard let clip = original.clips.firstIndex(where: { $0.id == clipID }) else {
            throw AnimationAuthoringError(.missingClip, itemID: clipID, message: "Clip does not exist.")
        }
        clipIndex = clip
        var tracks = original.clips[clip].tracks
        var pending = selection
        var changes: [Target: [Change]] = [:]
        // Version 1 has neither temporal curves nor rig tracks. A move
        // preserving order changes only the bounds and adjacency checks.
        var reuse = original.version == 1
        for index in tracks.indices {
            guard let ids = pending.removeValue(forKey: tracks[index].id) else { continue }
            let times = try Self.move(ids, by: offset, duration: original.clips[clip].duration, keys: &tracks[index].keys)
            if let times {
                let target = Target(node: tracks[index].nodeID, channel: tracks[index].channel.rawValue)
                changes[target] = times
            } else {
                reuse = false
            }
        }
        guard pending.isEmpty else {
            throw AnimationAuthoringError(.missingKey, itemID: "timeline", message: "Key does not exist.")
        }
        var draft = original
        draft.clips[clip].tracks = tracks
        if !reuse { try draft.validate() }
        updated = draft
        updates = reuse ? changes : [:]
    }

    private static func move(
        _ ids: Set<String>, by offset: Double, duration: Double, keys: inout [AnimationLibraryKey]
    ) throws -> [Change]? {
        let indices: [Int]
        if ids.count == 1, let id = ids.first {
            indices = keys.firstIndex { $0.id == id }.map { [$0] } ?? []
        } else {
            indices = keys.indices.filter { ids.contains(keys[$0].id) }
        }
        guard indices.count == ids.count else {
            throw AnimationAuthoringError(.missingKey, itemID: "timeline", message: "Key does not exist.")
        }
        for index in indices {
            let time = keys[index].time + offset
            guard time.isFinite, time >= 0, time <= duration else {
                throw AnimationAuthoringError(.invalidKey, itemID: keys[index].id, message: "Key time must be finite and inside the clip.")
            }
            keys[index].time = time
        }
        // Check the final positions together. A selected key can pass its
        // neighbor's old time while both keys retain their relative order.
        for index in indices {
            if (index > 0 && keys[index - 1].time >= keys[index].time)
                || (index + 1 < keys.count && keys[index].time >= keys[index + 1].time) {
                keys.sort { $0.time < $1.time }
                return nil
            }
        }
        return indices.map { Change(index: $0, time: keys[$0].time) }
    }

    /// The caller checks both snapshots. Preserve the old player's value
    /// buffers and rebuild just the time arrays of the affected channels.
    func applying(to clips: [SkeletalAnimationClip]) throws -> [SkeletalAnimationClip]? {
        guard !updates.isEmpty, clips.indices.contains(clipIndex),
            clips[clipIndex].name == original.runtimeName(for: original.clips[clipIndex].id)
        else {
            return nil
        }
        let clip = clips[clipIndex]
        var pending = updates
        var poses = clip.tracks
        var morphs = clip.morphTracks
        for (index, track) in poses.enumerated() {
            guard original.binding.nodes.indices.contains(track.nodeIndex) else {
                return nil
            }
            let target = Target(node: original.binding.nodes[track.nodeIndex].id, channel: track.path.rawValue)
            guard let changes = pending.removeValue(forKey: target) else { continue }
            var times = track.times
            for change in changes {
                guard times.indices.contains(change.index) else {
                    return nil
                }
                times[change.index] = change.time
            }
            poses[index] = try SkeletalAnimationTrack(
                nodeIndex: track.nodeIndex, path: track.path, interpolation: track.interpolation, times: times, values: track.values
            )
        }
        for (index, track) in morphs.enumerated() {
            guard original.binding.nodes.indices.contains(track.nodeIndex) else {
                return nil
            }
            let target = Target(node: original.binding.nodes[track.nodeIndex].id, channel: AnimationLibraryTrack.Channel.weights.rawValue)
            guard let changes = pending.removeValue(forKey: target) else { continue }
            var times = track.times
            for change in changes {
                guard times.indices.contains(change.index) else {
                    return nil
                }
                times[change.index] = change.time
            }
            morphs[index] = try MorphWeightsTrack(
                nodeIndex: track.nodeIndex, interpolation: track.interpolation, times: times, targetCount: track.targetCount, values: track.values
            )
        }
        guard pending.isEmpty else {
            return nil
        }
        var result = clips
        result[clipIndex] = try SkeletalAnimationClip(name: clip.name, tracks: poses, morphTracks: morphs, duration: clip.duration)
        return result
    }
}
