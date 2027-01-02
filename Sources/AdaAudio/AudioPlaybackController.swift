//
//  AudioPlaybackController.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/6/23.
//

import AdaECS
import AdaUtils
import Synchronization

/// A controller that manages audio playback of a resource.
///
/// You receive an audio playback controller by calling an entity’s ``Entity/prepareAudio(_:)`` method.
/// You typically pass an ``AudioResource`` instance to this call that tells the playback controller how to stream the contents of an audio file.
public struct AudioPlaybackController: @unchecked Sendable {
    /// The resource that provides the audio stream.
    public let resource: AudioResource

    let sound: Sound
    private let server: AudioServer
    private let pendingStart: PendingStart?
    private let playbackControls = PlaybackControls()

    private final class PlaybackControls: Sendable {
        let value = Mutex(Controls())
    }

    private struct Controls {
        var pitch: Float = 1
        var spread: Float = 0
        var variation: Float = 1
        var requestedBus: String?
    }

    private final class PendingStart: Sendable {
        let requested = Mutex(false)
    }

    /// The entity from which the audio stream emanates.
    public internal(set) weak var entity: Entity?

    init(resource: AudioResource, server: AudioServer, startAfterPoseUpdate: Bool = false) throws {
        self.resource = resource
        self.sound = try resource.getSound(using: server)
        self.server = server
        self.pendingStart = startAfterPoseUpdate ? PendingStart() : nil
        setBus(nil)
    }

    /// A Boolean that indicates whether playback is currently active.
    public var isPlaying: Bool {
        return self.sound.state == .playing
    }

    /// The volume of the audio resource.
    ///
    /// The volume is a value between 0.0 and 1.0, where 0.0 is the lowest volume and 1.0 is the highest volume.
    /// The default volume is 1.0.
    public var volume: Float {
        get {
            self.sound.volume
        }

        nonmutating set {
            self.sound.volume = newValue
        }
    }

    /// Enables position-based attenuation and panning for this playback instance.
    /// Changes take effect during playback without restarting the sound.
    public var spatializationEnabled: Bool {
        get { sound.spatializationEnabled }
        nonmutating set { sound.spatializationEnabled = newValue }
    }

    /// Changes playback pitch and rate together while preserving the current play's random factor.
    public var pitchScale: Float {
        get { playbackControls.value.withLock { $0.pitch } }
        nonmutating set {
            let pitch = newValue.isFinite && newValue > 0 ? newValue : 1
            playbackControls.value.withLock { state in
                guard state.pitch != pitch else { return }
                state.pitch = pitch
                sound.pitch = pitch * state.variation
            }
        }
    }

    /// Maximum random deviation from the base pitch, expressed as a percentage in `0...95`.
    public var pitchVariation: Float {
        get { playbackControls.value.withLock { $0.spread } }
        nonmutating set { playbackControls.value.withLock { $0.spread = newValue.isFinite ? min(95, max(0, newValue)) : 0 } }
    }

    /// The requested bus if the controller had to fall back to Master.
    public var unresolvedBus: String? {
        let route = playbackControls.value.withLock { $0.requestedBus }
        return route.flatMap { server.hasBus($0) ? nil : $0 }
    }

    /// Routes a playing sound without seeking or restarting it. `nil` selects Master.
    public func setBus(_ id: String?) {
        playbackControls.value.withLock {
            $0.requestedBus = id
            _ = server.route(sound, to: id)
        }
    }

    /// A Boolean you set to indicate whether the resource loops during playback.
    ///
    /// Set this value to true to tell the associated ``AudioPlaybackController`` instance to loop playback indefinitely.
    /// This lets you create ambient sound that never ends, for example.
    @discardableResult
    public func setLoop(_ isLooping: Bool) -> Self {
        self.sound.isLooping = isLooping
        return self
    }

    /// Plays the audio resource. Entity-bound spatial playback waits for the current frame's audio poses.
    public func play() {
        playbackControls.value.withLock { state in
            let spread = state.spread / 100
            state.variation = spread == 0 ? 1 : Float.random(in: (1 - spread)...(1 + spread))
            sound.pitch = state.pitch * state.variation
        }
        if spatializationEnabled, let pendingStart {
            pendingStart.requested.withLock { $0 = true }
        } else {
            performWithoutPendingStart { sound.start() }
        }
    }

    func startPendingPlayback() {
        pendingStart?.requested.withLock { requested in
            if requested {
                requested = false
                sound.start()
            }
        }
    }

    private func performWithoutPendingStart(_ action: () -> Void) {
        if let pendingStart {
            pendingStart.requested.withLock { requested in
                requested = false
                action()
            }
        } else {
            action()
        }
    }

    /// Pauses playback of the audio resource while maintaining the position in the audio stream.
    public func pause() {
        performWithoutPendingStart { sound.pause() }
    }

    /// Stops playback of the audio resource and discards the location in the audio stream.
    public func stop() {
        performWithoutPendingStart { sound.stop() }
    }

    /// A closure that the playback controller executes when it comes to the end of the audio stream.
    @discardableResult
    public func onCompleteHandler(_ block: @escaping () -> Void) -> Self {
        self.sound.onCompleteHandler {
            EventManager.default.send(AudioEvents.PlaybackCompleted(playbackController: self))
            block()
        }
        return self
    }

    /// Set the volume for the sound.
    @discardableResult
    public func setVolume(_ volume: Float) -> Self {
        self.volume = volume
        return self
    }
}
