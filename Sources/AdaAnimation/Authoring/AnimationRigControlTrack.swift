import Foundation
import Math

/// A clip channel for a specific reusable rig and stable control ID.
public struct AnimationRigControlTrack: Identifiable, Codable, Equatable, Sendable {
    public enum Channel: String, Codable, CaseIterable, Sendable { case position, rotation }
    public enum Interpolation: String, Codable, CaseIterable, Sendable { case step, linear }

    public var id: String
    public var rigID: String
    public var controlID: String
    public var channel: Channel
    public var interpolation: Interpolation
    public var keys: [AnimationLibraryKey]

    public init(
        id: String = UUID().uuidString,
        rigID: String,
        controlID: String,
        channel: Channel,
        interpolation: Interpolation = .linear,
        keys: [AnimationLibraryKey] = []
    ) {
        self.id = id
        self.rigID = rigID
        self.controlID = controlID
        self.channel = channel
        self.interpolation = interpolation
        self.keys = keys
    }

    func compile() throws -> SkeletalRigControlTrack {
        let values = keys.map { key in Vector4(key.value[0], key.value[1], key.value[2], channel == .rotation ? key.value[3] : 0) }
        let sampler = try SkeletalAnimationTrack(
            nodeIndex: 0,
            path: channel == .rotation ? .rotation : .translation,
            interpolation: interpolation == .step ? .step : .linear,
            times: keys.map(\.time),
            values: values
        )
        return .init(rigID: rigID, controlID: controlID, channel: channel, sampler: sampler)
    }
}

struct SkeletalRigControlTrack: Sendable {
    let rigID: String
    let controlID: String
    let channel: AnimationRigControlTrack.Channel
    let sampler: SkeletalAnimationTrack

    func authoredCopy() -> AnimationRigControlTrack {
        let keys = zip(sampler.times, sampler.values).map { time, value in
            let components = channel == .position ? [value.x, value.y, value.z] : [value.x, value.y, value.z, value.w]
            return AnimationLibraryKey(time: time, value: components)
        }
        return .init(rigID: rigID, controlID: controlID, channel: channel, interpolation: sampler.interpolation == .step ? .step : .linear, keys: keys)
    }
}

extension AnimationLibraryClip {
    /// Returns tracks with the requested target channels keyed at the supplied time. Reuses existing key IDs at that time.
    public func rigTracksByKeying(
        rigID: String,
        controlID: String,
        target: AnimationRigGraph.Target,
        at time: Double,
        channels: Set<AnimationRigControlTrack.Channel> = [.position, .rotation]
    ) -> [AnimationRigControlTrack] {
        var tracks = rigTracks ?? []
        for channel in AnimationRigControlTrack.Channel.allCases where channels.contains(channel) {
            let index = tracks.firstIndex { $0.rigID == rigID && $0.controlID == controlID && $0.channel == channel } ?? tracks.endIndex
            if index == tracks.endIndex { tracks.append(.init(rigID: rigID, controlID: controlID, channel: channel)) }
            let value: [Float] =
                channel == .position
                ? [target.position.x, target.position.y, target.position.z] : [target.rotation.x, target.rotation.y, target.rotation.z, target.rotation.w]
            if let key = tracks[index].keys.firstIndex(where: { $0.time == time }) {
                tracks[index].keys[key].value = value
            } else {
                tracks[index].keys.append(.init(time: time, value: value))
                tracks[index].keys.sort { $0.time < $1.time }
            }
        }
        return tracks
    }
}
