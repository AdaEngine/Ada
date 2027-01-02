//
//  AudioServer.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/3/23.
//

import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Foundation
import Logging
import Math
import Synchronization

enum AudioError: Error {
    case engineInitializationFailed
    case soundInitializationFailed
}

/// An instance that managed audio in the AdaEngine.
public final class AudioServer: Resource {
    nonisolated(unsafe) private static var defaultServer: AudioServer?

    /// The server belonging to the current offline recording, or the application server.
    public internal(set) static var shared: AudioServer! {
        get { unsafe offlineServer ?? defaultServer }
        set { unsafe defaultServer = newValue }
    }

    @TaskLocal package static var offlineServer: AudioServer?

    let engine: AudioEngine
    package let isIsolatedOutput: Bool
    private enum ProjectMixerLoad { case pending, loading, resolved }
    private let mixerLoad = Mutex(ProjectMixerLoad.pending)
    private var mixer: MiniAudioMixer? { unsafe (engine as? MiniAudioEngine)?.mixer }

    init(engine: AudioEngine, isIsolatedOutput: Bool = false) {
        self.engine = engine
        self.isIsolatedOutput = isIsolatedOutput
    }

    /// Initializes audio without a playback device when the active or configured renderer is headless.
    @_spi(AdaEngine)
    @MainActor
    public static func initialize() throws {
        if offlineServer != nil {
            return
        }
        unsafe self.shared = AudioServer(engine: try makeEngine())
    }

    @MainActor
    static func serverForPlugin(isolatedOutput: Bool, sharingOutputOf host: AudioServer? = nil) throws -> AudioServer {
        if let offlineServer {
            return offlineServer
        }
        if isolatedOutput {
            #if os(iOS)
            // Studio already owns the foreground audio device. Reopening its
            // Core Audio session blocks both Play and teardown of the old game.
            let output: AudioServer? = host ?? shared
            #else
            let output = host
            #endif
            if let engine = output?.engine as? MiniAudioEngine {
                return AudioServer(engine: try MiniAudioEngine(output: engine), isIsolatedOutput: true)
            }
            return AudioServer(engine: try makeEngine(), isIsolatedOutput: true)
        }
        try initialize()
        return shared.unwrap(message: "AudioServer did not initialize its shared instance.")
    }

    /// Prepares an independently owned preview with its own master gain and output lifetime.
    /// Headless rendering keeps preview output disabled, just like the shared server.
    @MainActor
    public static func preparePreview(from data: Data) throws -> AudioPlaybackController {
        let server = AudioServer(engine: try makeEngine())
        try server.start()
        let resource = try AudioResource(data: data, server: server)
        return try AudioPlaybackController(resource: resource, server: server)
    }

    @MainActor
    private static func makeEngine() throws -> MiniAudioEngine {
        // Keep decoding and playback APIs available without opening an output device.
        // The active backend takes precedence over configuration changed after startup.
        let backend = unsafe RenderEngine.shared?.type ?? RenderEngine.configurations.preferredBackend
        return try MiniAudioEngine(headless: backend == .headless)
    }

    func update(_ deltaTime: AdaUtils.TimeInterval) {
        self.engine.update(deltaTime)
    }

    /// Settings defining the active bus hierarchy, authored gains and snapshots.
    public var mixerConfiguration: AudioMixerConfiguration { unsafe mixer?.configuration ?? .init() }

    /// Replaces the authored mixer after validating its complete bus topology.
    public func configureMixer(_ configuration: AudioMixerConfiguration) throws {
        try mixerLoad.withLock { load in
            unsafe try mixer?.configure(configuration)
            load = .resolved
        }
    }

    /// Levels measured after bus processing, or `nil` for an unavailable bus.
    public func busLevels(_ id: String) -> AudioBusLevels? { unsafe mixer?.levels(id) }

    public var mixerSnapshotStatus: AudioMixerSnapshotStatus? { unsafe mixer?.snapshotStatus }

    /// Sets the player's independent category volume as a linear multiplier in `0...1`.
    public func setBusVolume(_ volume: Float, for id: String) { unsafe mixer?.setPlayerGain(volume, for: id) }

    /// Auditions the given bus and its descendants. Pass `nil` to hear the full mix.
    public func soloBus(_ id: String?) { unsafe mixer?.setSolo(id) }

    /// Applies a named snapshot by stable identifier over the supplied duration in seconds.
    public func applyMixerSnapshot(_ id: String, duration: Double = 0) throws {
        unsafe try mixer?.applySnapshot(id, duration: duration)
    }

    func route(_ sound: Sound, to id: String?) -> Bool {
        guard let sound = unsafe sound as? MiniSound, let mixer else { return id == nil }
        return unsafe mixer.route(sound, to: id)
    }

    func hasBus(_ id: String) -> Bool { unsafe mixer?.hasBus(id) ?? false }

    func loadProjectMixer() async {
        let shouldLoad = mixerLoad.withLock { load -> Bool in
            guard load == .pending else { return false }
            load = .loading
            return true
        }
        guard shouldLoad else { return }
        defer { mixerLoad.withLock { if $0 == .loading { $0 = .resolved } } }
        do {
            guard let resource = try await AssetsManager.load(AudioProjectMixerAsset.self, at: AudioMixerConfiguration.assetPath).asset else { return }
            try mixerLoad.withLock { load in
                if load == .loading { unsafe try mixer?.configure(resource.configuration) }
            }
        } catch AssetError.notExistAtPath {
            // Legacy projects use the implicit Master bus.
        } catch {
            Logger(label: "org.adaengine.audiomixer").warning("Could not load the project audio mixer: \(error)")
        }
    }

    /// Linear master gain applied to all audio. Negative values are clamped to zero.
    public var masterVolume: Float {
        get { engine.masterVolume }
        set { engine.masterVolume = max(0, newValue) }
    }

    public func start() throws {
        try self.engine.start()
    }

    public func stop() throws {
        try self.engine.stop()
    }

    // MARK: - Public

    /// Create an ``AudioPlaybackController`` instance which can be play in any time.
    /// - Note: You managed audio playback controller by yourself and be careful about memory leaks.
    public func prepareAudio(_ resource: AudioResource) -> AudioPlaybackController {
        prepareAudio(resource, startAfterPoseUpdate: false)
    }

    func prepareAudio(_ resource: AudioResource, startAfterPoseUpdate: Bool) -> AudioPlaybackController {
        do {
            return try AudioPlaybackController(resource: resource, server: self, startAfterPoseUpdate: startAfterPoseUpdate)
        } catch {
            fatalError("[AudioServer] Can't create sound from resource \(error)")
        }
    }

    /// Create a microphone capture session that records raw PCM audio.
    public func makeMicrophoneCapture(
        configuration: AudioCaptureConfiguration = .default
    ) throws -> AudioCaptureSession {
        try self.engine.makeMicrophoneCapture(configuration: configuration)
    }
}

struct AudioProjectMixerAsset: Asset {
    var assetMetaInfo: AssetMetaInfo?
    let configuration: AudioMixerConfiguration

    static var maximumEncodedBytes: Int? { 1_048_576 }
    static func extensions() -> [String] { ["adamix"] }

    init(from decoder: AssetDecoder) throws {
        configuration = try JSONDecoder().decode(AudioMixerConfiguration.self, from: decoder.assetData)
        _ = try configuration.routingOrder()
    }

    func encodeContents(with encoder: AssetEncoder) throws { try encoder.encode(configuration) }
}

/// Interface describes audio listener entity in spatial audio scene.
protocol AudioEngineListener: AnyObject, Sendable {
    var position: Vector3 { get set }
    var direction: Vector3 { get set }
    var velocity: Vector3 { get set }
    var worldUp: Vector3 { get set }

    var isEnabled: Bool { get set }

    func setCone(innerAngle: Angle, outerAngle: Angle, outerGain: Float)

    var innerAngle: Angle { get }
    var outerAngle: Angle { get }
    var outerGain: Float { get }
}

/// Events associated with audio playback.
public enum AudioEvents {
    /// Audio playback completed.
    public struct PlaybackCompleted: Event {
        /// The audio playback controller that triggered the event.
        public let playbackController: AudioPlaybackController
    }
}
