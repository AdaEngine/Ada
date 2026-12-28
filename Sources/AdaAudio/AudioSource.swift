//
//  AudioSource.swift
//  AdaEngine
//

import AdaAssets
import AdaECS
import Foundation

/// A serializable sound on an entity: scene files, the Studio inspector and scripts all use it.
///
/// ``AudioSourceSystem`` loads ``source`` through the asset system and plays it from the entity's position.
/// Disable ``spatializationEnabled`` on music or interface sounds. A script triggers a sound by setting
/// ``play`` to `true` (the system restarts the sound and clears the flag) and ends it with ``stop``.
@Component
public struct AudioSource: Codable, Equatable, Sendable {
    /// Project-relative `@res://` path to a WAV, MP3, FLAC or Ogg Vorbis file.
    public var source: String
    /// Linear gain in `0...1`.
    public var volume: Float
    public var loops: Bool
    /// Plays once as soon as the sound has loaded.
    public var autoplay: Bool
    /// Request: start (or restart) the sound from the beginning. The system resets it to `false`.
    public var play: Bool
    /// Request: stop the sound. The system resets it to `false`.
    public var stop: Bool

    /// Apply position-based attenuation and panning. Defaults to true in new and older scenes.
    public var spatializationEnabled: Bool
    /// Persistent mixer bus identifier. A missing bus plays through Master.
    public var bus: String?
    /// Positive playback rate and pitch multiplier. Unity pitch is `1`.
    public var pitchScale: Float
    /// Random pitch range in percent, selected once on each play request.
    public var pitchVariation: Float

    public init(
        source: String = "",
        volume: Float = 1,
        loops: Bool = false,
        autoplay: Bool = false,
        play: Bool = false,
        stop: Bool = false,
        spatializationEnabled: Bool = true,
        bus: String? = nil,
        pitchScale: Float = 1,
        pitchVariation: Float = 0
    ) {
        self.source = source
        self.volume = volume
        self.loops = loops
        self.autoplay = autoplay
        self.play = play
        self.stop = stop
        self.spatializationEnabled = spatializationEnabled
        self.bus = bus
        self.pitchScale = pitchScale
        self.pitchVariation = pitchVariation
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            source: try values.decodeIfPresent(String.self, forKey: .source) ?? "",
            volume: try values.decodeIfPresent(Float.self, forKey: .volume) ?? 1,
            loops: try values.decodeIfPresent(Bool.self, forKey: .loops) ?? false,
            autoplay: try values.decodeIfPresent(Bool.self, forKey: .autoplay) ?? false,
            play: try values.decodeIfPresent(Bool.self, forKey: .play) ?? false,
            stop: try values.decodeIfPresent(Bool.self, forKey: .stop) ?? false,
            spatializationEnabled: try values.decodeIfPresent(Bool.self, forKey: .spatializationEnabled) ?? true,
            bus: try values.decodeIfPresent(String.self, forKey: .bus),
            pitchScale: try values.decodeIfPresent(Float.self, forKey: .pitchScale) ?? 1,
            pitchVariation: try values.decodeIfPresent(Float.self, forKey: .pitchVariation) ?? 0
        )
    }

    func apply(to controller: AudioPlaybackController, on entity: Entity) {
        controller.volume = max(0, min(volume, 1))
        controller.pitchScale = pitchScale
        controller.pitchVariation = pitchVariation
        controller.setBus(bus)
        controller.setLoop(loops)
        if let position = entity.audioWorldPosition {
            controller.sound.position = position
        }
        if controller.spatializationEnabled != spatializationEnabled {
            controller.spatializationEnabled = spatializationEnabled
        }
    }
}

/// Runtime status of an ``AudioSource``.
public struct AudioSourceState: Component {
    public let path: String
    public let error: String?
    let controller: AudioPlaybackController?

    init(path: String, controller: AudioPlaybackController? = nil, error: String? = nil) {
        self.path = path
        self.controller = controller
        self.error = error
    }

    public var isPlaying: Bool { controller?.isPlaying ?? false }
    public var unresolvedBus: String? { controller?.unresolvedBus }
}

/// Loads changed ``AudioSource`` paths and applies volume, looping and play/stop requests every update.
@PlainSystem(dependencies: [.after(AudioSystem.self)])
public struct AudioSourceSystem {
    @Query<Entity, AudioSource> private var sources
    @Query<Entity, AudioSourceState> private var states
    @Commands private var commands
    @Res<AudioServer?> private var audioServer

    public init(world _: World) {}

    public func update(context _: UpdateContext) async {
        guard let server = audioServer else {
            return
        }
        await server.loadProjectMixer()
        states.forEach { entity, state in
            guard entity.components[AudioSource.self] == nil else {
                return
            }
            state.controller?.stop()
            let id = entity.id
            commands.queue.push { world in world.getEntityByID(id)?.components[AudioSourceState.self] = nil }
        }
        var loads: [(Entity.ID, String)] = []
        sources.forEach { entity, source in
            guard let state = entity.components[AudioSourceState.self], state.path == source.source else {
                if !source.source.isEmpty { loads.append((entity.id, source.source)) }
                return
            }
            guard let controller = state.controller else {
                return
            }
            source.apply(to: controller, on: entity)
            if source.stop { controller.stop() }
            if source.play {
                controller.stop()
                controller.play()
            }
            if source.play || source.stop {
                let id = entity.id
                commands.queue.push { world in
                    guard var current = world.getEntityByID(id)?.components[AudioSource.self] else {
                        return
                    }
                    current.play = false
                    current.stop = false
                    world.getEntityByID(id)?.components[AudioSource.self] = current
                }
            }
        }
        for (id, path) in loads {
            let result: Result<AudioResource, AssetError>
            do {
                result = .success(try await AssetsManager.load(AudioResource.self, at: path).asset)
            } catch {
                result = .failure(.message(error.localizedDescription))
            }
            commands.queue.push { world in
                guard let owner = world.getEntityByID(id),
                      var source = owner.components[AudioSource.self], source.source == path else {
                    return
                }
                owner.components[AudioSourceState.self]?.controller?.stop()
                do {
                    let resource = try result.get()
                    let controller = try AudioPlaybackController(resource: resource, server: server)
                    source.apply(to: controller, on: owner)
                    if source.play || (source.autoplay && !source.stop) {
                        controller.play()
                    }
                    if source.play || source.stop {
                        source.play = false
                        source.stop = false
                        owner.components[AudioSource.self] = source
                    }
                    owner.components[AudioSourceState.self] = AudioSourceState(path: path, controller: controller)
                } catch {
                    owner.components[AudioSourceState.self] = AudioSourceState(path: path, error: error.localizedDescription)
                }
            }
        }
    }
}
