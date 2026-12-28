@_spi(Internal) @testable import AdaApp
import AdaAssets
@testable import AdaAudio
import AdaEngine
import AdaScripting
import Foundation
import Testing

@MainActor
@Suite("Audio source component", .serialized)
struct AudioSourceTests {
    private static func makeApp(server: AudioServer? = nil) async throws -> AppWorlds {
        let server = try server ?? AudioServer(engine: MiniAudioEngine(headless: true))
        unsafe AudioServer.shared = server
        AudioReceiver.registerComponent()
        AudioComponent.registerComponent()
        AudioPlaybacksControllers.registerComponent()
        AudioSource.registerComponent()
        AudioSourceState.registerComponent()
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin())
        try await app.build()
        app.insertResource(server)
        app.addSystem(AudioSystem.self, on: .updateAudio)
        app.addSystem(AudioSourceSystem.self, on: .updateAudio)
        return app
    }

    private static func writeSound() throws -> URL {
        var spec = SoundSpec()
        spec.voices = [SoundVoice(wave: .sine, frequency: 523, duration: 0.5)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AudioSource-\(UUID()).wav")
        try WAVWriter().encode(SoundSynth.render(spec)).write(to: url)
        return url
    }

    private static func updateAudio(in app: AppWorlds) async {
        await app.main.runScheduler(.postUpdate, deltaTime: 1 / 60)
        await app.main.runScheduler(.updateAudio, deltaTime: 1 / 60)
    }

    /// Runs updates until `condition` holds; the system loads asynchronously and applies results through commands.
    private static func run(_ app: AppWorlds, until condition: () -> Bool) async throws {
        for _ in 0..<60 where !condition() {
            await Self.updateAudio(in: app)
            try await Task.sleep(for: .milliseconds(20))
        }
        await Self.updateAudio(in: app)
    }

    @Test("The component keeps its fields when scenes are saved and loaded")
    func codable() throws {
        let source = AudioSource(source: "@res://Audio/jump.wav", volume: 0.4, loops: true, autoplay: true)
        let decoded = try JSONDecoder().decode(AudioSource.self, from: JSONEncoder().encode(source))
        #expect(decoded == source)
        #expect(AudioSource().autoplay == false && AudioSource().volume == 1)
    }

    @Test("Scene playback settings survive disk serialization")
    func mixerSettingsRoundTrip() throws {
        let input = Data(#"{"source":"step.wav","bus":"sfx","pitchScale":1.25,"pitchVariation":5}"#.utf8)
        let value = try JSONDecoder().decode(AudioSource.self, from: input)
        let encoded = try JSONEncoder().encode(value)
        let payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(payload["bus"] as? String == "sfx")
        #expect(payload["pitchScale"] as? Double == 1.25)
        #expect(payload["pitchVariation"] as? Double == 5)
    }

    @Test("Legacy scene sources are spatial by default and explicit opt-out survives serialization")
    func spatialSceneCompatibility() throws {
        for (fields, expected) in [("", true), (", \"spatializationEnabled\": false", false)] {
            let json = Data("{\"source\": \"test.wav\"\(fields)}".utf8)
            let source = try JSONDecoder().decode(AudioSource.self, from: json)
            let encoded = try JSONEncoder().encode(source)
            let payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            #expect(payload["spatializationEnabled"] as? Bool == expected)
        }
    }

    @Test("Autoplay uses the source and listener poses from the first audible buffer")
    func spatialAutoplay() async throws {
        let renderer = try OfflineAudioRenderer()
        let app = try await Self.makeApp(server: renderer.server)
        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let listener = app.main.spawn("Listener") {
            AudioReceiver()
            Transform(position: [10, 0, 0])
        }
        let source = app.main.spawn("Source") {
            AudioSource(source: url.path, loops: true, autoplay: true)
            Transform(position: [8, 0, -1])
        }
        try await Self.run(app) { source.components[AudioSourceState.self]?.isPlaying == true }
        let initial = try energy(renderer.render(frameCount: 1024))
        #expect(initial.left > 0.001)
        #expect(initial.left > initial.right * 1.5)

        listener.components[Transform.self]?.rotation = Quat(axis: [0, 1, 0], angle: .pi)
        await Self.updateAudio(in: app)
        let turned = try energy(renderer.render(frameCount: 2048))
        #expect(turned.right > turned.left * 1.5)

        source.components[Transform.self]?.position = [2, 0, -4]
        await Self.updateAudio(in: app)
        let farther = try energy(renderer.render(frameCount: 2048))
        #expect(farther.left + farther.right < (turned.left + turned.right) * 0.6)

        source.components[Transform.self]?.position = [8, 0, -1]
        listener.components[Transform.self]?.rotation = Quat(axis: [0, 0, 1], angle: .pi)
        await Self.updateAudio(in: app)
        let rolled = try energy(renderer.render(frameCount: 4096))
        #expect(rolled.right > rolled.left * 1.5)
    }

    @Test("Swift playback uses the current pose for entity and component controllers")
    func swiftPlaybackUsesCurrentPose() async throws {
        let renderer = try OfflineAudioRenderer()
        let app = try await Self.makeApp(server: renderer.server)
        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let resource = try AudioResource.create(from: url)
        let entity = app.main.spawn {
            Transform(position: [-3, 0, -2])
        }
        let cached = entity.prepareAudio(resource)
        entity.components[Transform.self]?.position = [3, 0, -2]
        let right = entity.playAudio(resource)
        #expect(cached.sound === right.sound)
        #expect(!right.isPlaying)
        await Self.updateAudio(in: app)
        let fromRight = try energy(renderer.render(frameCount: 1024))
        #expect(fromRight.right > fromRight.left * 1.5)
        right.stop()
        _ = try renderer.render(frameCount: 1024)

        let component = AudioComponent(resource: resource)
        app.main.spawn {
            component
            Transform(position: [-3, 0, -2])
        }
        component.playbackController.play()
        #expect(!component.playbackController.isPlaying)
        await Self.updateAudio(in: app)
        let fromLeft = try energy(renderer.render(frameCount: 1024))
        #expect(fromLeft.left > fromLeft.right * 1.5)
    }

    @Test("AdaScript can change one playing source independently without restarting it")
    func scriptChangesSpatialization() async throws {
        let renderer = try OfflineAudioRenderer()
        let app = try await Self.makeApp(server: renderer.server)
        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let source = app.main.spawn("Music") {
            AudioSource(source: url.path, volume: 0.6, loops: true, autoplay: true)
            Transform(position: [-6, 0, -3])
        }
        let independent = app.main.spawn("Another source") {
            AudioSource(source: url.path)
            Transform(position: [-6, 0, -3])
        }
        try await Self.run(app) {
            source.components[AudioSourceState.self]?.isPlaying == true && independent.components[AudioSourceState.self]?.controller != nil
        }
        let controller = try #require(source.components[AudioSourceState.self]?.controller)
        let other = try #require(independent.components[AudioSourceState.self]?.controller)
        let spatial = try energy(renderer.render(frameCount: 4096))
        #expect(spatial.left > spatial.right * 1.5)
        let plugin = try AdaScriptPlugin(source: """
        @access(write: [AudioSource])
        @system(id: "test.audio-music-mode", scheduler: "update")
        class MusicMode {
            @query(AudioSource) var sources;
            func update(context) {
                for (var row in sources) {
                    if (row.audioSource.autoplay) {
                        row.audioSource.spatializationEnabled = false;
                    }
                }
            }
        }
        """, name: "Music mode")
        plugin.setup(in: app)
        defer { plugin.destroy(for: app) }
        await app.main.runScheduler(.update, deltaTime: 1 / 60)
        await Self.updateAudio(in: app)
        try #require(plugin.diagnostics.isEmpty, "\(plugin.diagnostics)")
        let current = try #require(source.components[AudioSourceState.self]?.controller)
        #expect(current.sound === controller.sound)
        #expect(current.isPlaying && current.sound.isLooping)
        #expect(current.volume == 0.6)
        #expect(!current.spatializationEnabled)
        #expect(other.spatializationEnabled)
        let flat = try energy(renderer.render(frameCount: 4096))
        #expect(flat.left > 0.001)
        #expect(abs(flat.left - flat.right) < flat.left * 0.05)
    }

    private func energy(_ samples: [Float]) -> (left: Float, right: Float) {
        var left: Float = 0
        var right: Float = 0
        for index in stride(from: 0, to: samples.count, by: 2) {
            left += samples[index] * samples[index]
            right += samples[index + 1] * samples[index + 1]
        }
        return (left, right)
    }

    @Test("Autoplay starts a loaded sound, and play and stop requests are consumed")
    func playsAndStops() async throws {
        let app = try await Self.makeApp()
        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let entity = app.main.spawn("Music") {
            AudioSource(source: url.path, volume: 0.5, loops: true, autoplay: true)
            Transform()
        }
        try await Self.run(app) { entity.components[AudioSourceState.self]?.isPlaying == true }
        let state = try #require(entity.components[AudioSourceState.self])
        #expect(state.error == nil && state.path == url.path)
        #expect(state.isPlaying)

        entity.components[AudioSource.self]?.stop = true
        try await Self.run(app) { entity.components[AudioSource.self]?.stop == false }
        #expect(entity.components[AudioSourceState.self]?.isPlaying == false)

        entity.components[AudioSource.self]?.play = true
        try await Self.run(app) { entity.components[AudioSource.self]?.play == false }
        #expect(entity.components[AudioSourceState.self]?.isPlaying == true)
    }

    @Test("World gain controls only that world's playback even when both use one cached file")
    func cachedAudioSourceUsesItsOwningMixer() async throws {
        let previousServer = unsafe AudioServer.shared
        defer { unsafe AudioServer.shared = previousServer }
        let first = try OfflineAudioRenderer()
        let second = try OfflineAudioRenderer()
        let firstApp = try await Self.makeApp(server: first.server)
        let secondApp = try await Self.makeApp(server: second.server)
        unsafe AudioServer.shared = first.server

        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let cached = try await AssetsManager.load(AudioResource.self, at: url.path)
        let firstSource = firstApp.main.spawn("First") {
            AudioSource(source: url.path, loops: true, autoplay: true, spatializationEnabled: false)
        }
        let secondSource = secondApp.main.spawn("Second") {
            AudioSource(source: url.path, loops: true, autoplay: true, spatializationEnabled: false)
        }
        try await Self.run(firstApp) { firstSource.components[AudioSourceState.self]?.isPlaying == true }
        try await Self.run(secondApp) { secondSource.components[AudioSourceState.self]?.isPlaying == true }
        let firstController = try #require(firstSource.components[AudioSourceState.self]?.controller)
        let secondController = try #require(secondSource.components[AudioSourceState.self]?.controller)
        #expect(firstController.resource === cached.asset)
        #expect(secondController.resource === cached.asset)

        let secondBeforeMute = try energy(second.render(frameCount: 1024))
        #expect(secondBeforeMute.left > 0.001)
        second.server.masterVolume = 0
        let secondMuted = try energy(second.render(frameCount: 1024))
        let firstUnaffected = try energy(first.render(frameCount: 1024))
        #expect(secondMuted.left < 0.001)
        #expect(firstUnaffected.left > 0.001)
        second.server.masterVolume = 1
        let secondRestored = try energy(second.render(frameCount: 1024))
        #expect(secondRestored.left > 0.001)
    }

    @Test("A missing file is reported on the state instead of crashing, and removing the component stops playback")
    func errorsAndRemoval() async throws {
        let app = try await Self.makeApp()
        let broken = app.main.spawn("Broken") { AudioSource(source: "/nonexistent/sound.wav", autoplay: true) }
        let url = try Self.writeSound()
        defer { try? FileManager.default.removeItem(at: url) }
        let working = app.main.spawn("Working") { AudioSource(source: url.path, autoplay: true) }
        try await Self.run(app) {
            broken.components[AudioSourceState.self]?.error != nil && working.components[AudioSourceState.self]?.isPlaying == true
        }
        #expect(broken.components[AudioSourceState.self]?.error != nil)
        #expect(working.components[AudioSourceState.self]?.isPlaying == true)

        working.components[AudioSource.self] = nil
        try await Self.run(app) { working.components[AudioSourceState.self] == nil }
        #expect(working.components[AudioSourceState.self] == nil)
    }
}
