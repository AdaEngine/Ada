//
//  AudioPlugin.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/6/23.
//

import AdaApp
import AdaAssets
import AdaECS
import AdaRender
import AdaTransform
import AdaUtils
import Logging
import Math

/// A plugin that adds audio capabilities to the world.
public struct AudioPlugin: Plugin {
    private let logger = Logger(label: "org.adaengine.audioplugin")
    private let outputGain: Float
    private let isolatedOutput: Bool

    /// - Parameter masterVolume: Linear master gain applied once the audio server starts.
    public init(masterVolume outputGain: Float = 1) {
        self.init(outputGain: outputGain, isolatedOutput: false)
    }

    /// Uses an independently controlled output for a hosted game.
    @_spi(AdaEngine)
    public init(outputGain: Float = 1, isolatedOutput: Bool) {
        self.outputGain = outputGain
        self.isolatedOutput = isolatedOutput
    }

    public func setup(in app: borrowing AppWorlds) {
        // Registered even when no audio device is available, so scenes that use sounds still load.
        AssetsManager.registerAssetType(AudioResource.self)
        AssetsManager.registerAssetType(AudioProjectMixerAsset.self)
        AudioSource.registerComponent()
        AudioSourceState.registerComponent()
        do {
            let audioServer = try AudioServer.serverForPlugin(isolatedOutput: isolatedOutput)
            try audioServer.start()
            audioServer.masterVolume = outputGain
            AudioComponent.registerComponent()
            AudioReceiver.registerComponent()
            AudioPlaybacksControllers.registerComponent()

            app
                .insertResource(audioServer)
                .addSystem(AudioSystem.self, on: .updateAudio)
                .addSystem(AudioSourceSystem.self, on: .updateAudio)
                .addSystem(AudioMixerUpdateSystem.self, on: .updateAudio)
        } catch {
            logger.error("Failed to setup AudioPlugin with error: \(error)")
        }
    }

    public func destroy(for app: borrowing AppWorlds) {
        do {
            try app.main.getResource(AudioServer.self)?.stop()
        } catch {
            logger.error("Failed to destroy AudioServer with error: \(error)")
        }
    }
}

/// A component that holds an ``AudioPlaybackController`` for an audio resource.
///
/// Use this component to play audio on an entity.
///
/// - Note: Audio component will be automatically freed when entity is removed from memory and nobody own a reference to the playback controller.
///
/// When you create an audio playback controller engine will automatically update position for spatial audio.
@Component
public struct AudioComponent {
    /// The playback controller for the audio component.
    public let playbackController: AudioPlaybackController

    /// Creates a new audio component with the specified audio resource.
    ///
    /// - Parameter resource: The audio resource to play.
    public init(resource: AudioResource, spatializationEnabled: Bool = true) {
        self.playbackController = AudioServer.shared.prepareAudio(resource, startAfterPoseUpdate: true)
        self.playbackController.spatializationEnabled = spatializationEnabled
    }
}

/// AudioReceiver should be used for spatial audio.
@Component
public struct AudioReceiver {
    internal var audioListener: AudioEngineListener?

    public init() {}

    /// A Boolean that indicates whether the audio receiver is enabled.
    ///
    /// Set this value to false to disable the audio receiver.
    public var isEnabled: Bool {
        get {
            audioListener?.isEnabled ?? false
        }

        set {
            audioListener?.isEnabled = newValue
        }
    }
}

/// A system that manages audio resources for spatial audio.
@PlainSystem
public struct AudioSystem {
    @Query<Entity, AudioPlaybacksControllers>
    private var audioPlaybacksControllersQuery

    @Query<Entity, AudioComponent>
    private var audioComponents

    @Query<Entity, Ref<AudioReceiver>, Transform>
    private var audioReceiverQuery

    @Res<AudioServer>
    private var audioServer

    public init(world _: World) {}

    public func update(context _: UpdateContext) {
        audioReceiverQuery.forEach { entity, receiver, _ in
            guard entity.components[Camera.self]?.isActive != false,
                  let pose = entity.audioWorldTransform else { return }
            let listener = receiver.audioListener ?? audioServer.engine.getAudioListener(at: 0)
            let direction = -pose.z.xyz.normalized
            let up = pose.y.xyz.normalized
            listener.position = pose.origin
            if direction.squaredLength > 0, direction != listener.direction {
                listener.direction = direction
            }
            if up.squaredLength > 0, up != listener.worldUp {
                listener.worldUp = up
            }
            if receiver.audioListener == nil { receiver.audioListener = listener }
        }
        audioPlaybacksControllersQuery.forEach { entity, audio in
            let position = entity.audioWorldPosition ?? .zero
            for controller in audio.controllers {
                controller.sound.position = position
                controller.startPendingPlayback()
            }
        }
        audioComponents.forEach { entity, audio in
            audio.playbackController.sound.position = entity.audioWorldPosition ?? .zero
            audio.playbackController.startPendingPlayback()
        }
    }
}

@PlainSystem(dependencies: [.after(AudioSourceSystem.self)])
struct AudioMixerUpdateSystem {
    @Res<AudioServer> private var audioServer

    init(world _: World) {}

    func update(context _: UpdateContext) {
        audioServer.update(0)
    }
}

extension Entity {
    var audioWorldTransform: Transform3D? {
        guard let local = components[Transform.self] else {
            return nil
        }
        if components[RelationshipComponent.self]?.parent != nil,
           let global = components[GlobalTransform.self] {
            return global.matrix
        }
        return local.matrix
    }

    var audioWorldPosition: Vector3? { audioWorldTransform?.origin }
}

/// Holds ``AudioPlaybackController`` to control their lifetimes
@Component
public struct AudioPlaybacksControllers {
    /// The playback controllers for the audio playback controllers.
    public var controllers: [AudioPlaybackController] = []
}

extension Entity {
    /// Create a new ``AudioPlaybackController`` for audio resource or returns existings once if ``AudioResource`` being used earlier for this entity.
    ///
    /// - Note: Audio controller will be automatically freed when entity is removed from memory and nobody own a reference to the playback controller.
    ///
    /// When you create an audio playback controller engine will automatically update position for spatial audio.
    @MainActor
    public func prepareAudio(_ resource: AudioResource) -> AudioPlaybackController {
        var controllers = self.components[AudioPlaybacksControllers.self] ?? AudioPlaybacksControllers()
        if let controller = controllers.controllers.first(where: { $0.resource === resource }) {
            return controller
        }

        let server = world?.getResource(AudioServer.self) ?? AudioServer.shared
        var playbackController = server.unwrap(message: "AudioServer did not initialize its shared instance.")
            .prepareAudio(resource, startAfterPoseUpdate: true)
        playbackController.entity = self
        playbackController.spatializationEnabled = true
        controllers.controllers.append(playbackController)
        self.components += controllers

        return playbackController
    }

    /// Plays sound from an audio resource on this entity.
    ///
    /// An ``AudioPlaybackController`` instance that you use to manage audio playback.
    /// Use the controller to set playback characteristics like gain and spatialization, and then start or stop playback.
    ///
    /// Spatial playback starts after this frame's source and listener poses have been applied.
    @MainActor
    @discardableResult
    public func playAudio(_ resource: AudioResource) -> AudioPlaybackController {
        let controller = self.prepareAudio(resource)
        controller.play()
        return controller
    }

    /// Stops audio playback.
    ///
    /// You can stop a specific ``AudioPlaybackController`` instance from playing a particular resource
    /// by calling the controller’s ``AudioPlaybackController/stop()`` method.
    /// To stop all controllers associated with a particular Entity instance with a single call, use the ``Entity/stopAllAudio()`` method instead.
    @MainActor
    public func stopAllAudio() {
        self.components[AudioPlaybacksControllers.self]?.controllers.forEach { $0.stop() }
        self.components += AudioPlaybacksControllers()
    }
}
