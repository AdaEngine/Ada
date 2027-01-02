import AdaApp
import AdaAssets
@testable import AdaAudio
import AdaECS
@testable import AdaRender
import miniaudio
import Testing

@MainActor
@Suite("Headless audio", .serialized)
struct HeadlessAudioTests {
    @Test("Game restarts replace only the game mixer on a live host output")
    func hostedGameAudioReusesOutputAndStopsOnRestart() throws {
        let previousServer = unsafe AudioServer.shared
        let previousBackend = unsafe RenderEngine.configurations.preferredBackend
        defer {
            unsafe AudioServer.shared = previousServer
            unsafe RenderEngine.configurations.preferredBackend = previousBackend
        }
        unsafe RenderEngine.configurations.preferredBackend = .headless
        let host = try OfflineAudioRenderer()
        unsafe AudioServer.shared = host.server
        var spec = SoundSpec()
        spec.voices = [SoundVoice(wave: .sine, frequency: 440, duration: 0.1)]
        let resource = try AudioResource.create(from: WAVWriter().encode(SoundSynth.render(spec)))
        func audible() throws -> Bool {
            try host.render(frameCount: 1024).contains { abs($0) > 0.001 }
        }

        for _ in 0..<4 {
            let game = try AudioServer.serverForPlugin(isolatedOutput: true, sharingOutputOf: host.server)
            let engine = try #require(game.engine as? MiniAudioEngine)
            #expect(unsafe ma_engine_get_device(engine.engine.enginePtr) == nil)
            #expect(unsafe AudioServer.shared === host.server)
            #expect(game !== host.server)
            #expect(game.masterVolume == 1)
            try game.start()
            let voice = game.prepareAudio(resource).setLoop(true)
            voice.spatializationEnabled = false
            voice.play()
            try #require(try audible(), "Hosted audio must reach the existing output")
            game.masterVolume = 0
            #expect(try !audible())
            #expect(host.server.masterVolume == 1)
            game.masterVolume = 0.5
            #expect(try audible())
            try game.stop()
            #expect(try !audible())
            try game.start()
            #expect(try audible())
            try game.stop()
            voice.stop()
        }
        let hostVoice = host.server.prepareAudio(resource).setLoop(true)
        hostVoice.spatializationEnabled = false
        hostVoice.play()
        #expect(try audible())
        hostVoice.stop()
    }

    @Test("Headless rendering keeps audio resources usable without a playback device")
    func headlessPluginDoesNotOpenPlaybackDevice() throws {
        let previousBackend = unsafe RenderEngine.configurations.preferredBackend
        let previousServer = unsafe AudioServer.shared
        defer {
            unsafe RenderEngine.configurations.preferredBackend = previousBackend
            unsafe AudioServer.shared = previousServer
        }

        unsafe RenderEngine.configurations.preferredBackend = .headless
        try RenderEngine.setupRenderEngine()
        let renderer = unsafe try #require(RenderEngine.shared)
        try #require(renderer.type == .headless)

        // A later preference change must not make an already headless process audible.
        unsafe RenderEngine.configurations.preferredBackend = .saga
        let app = AppWorlds(main: World())
        let plugin = AudioPlugin(masterVolume: 0.7)
        plugin.setup(in: app)
        defer { plugin.destroy(for: app) }

        let server = try #require(app.getResource(AudioServer.self))
        let engine = try #require(server.engine as? MiniAudioEngine)
        #expect(unsafe ma_engine_get_device(engine.engine.enginePtr) == nil)
        #expect(server.masterVolume == 0.7)

        var spec = SoundSpec()
        spec.voices = [SoundVoice(wave: .sine, frequency: 440, duration: 0.1)]
        let resource = try AudioResource.create(from: WAVWriter().encode(SoundSynth.render(spec)))
        let controller = server.prepareAudio(resource).setLoop(true)
        controller.play()
        #expect(controller.isPlaying)
        try server.stop()
        try server.start()
        #expect(unsafe ma_engine_get_device(engine.engine.enginePtr) == nil)
        controller.stop()
        #expect(!controller.isPlaying)
    }
}
