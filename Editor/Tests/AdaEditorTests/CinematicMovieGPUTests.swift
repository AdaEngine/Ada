@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite(.serialized) struct CinematicMovieGPUTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_CINEMATIC_GPU"] == "1"))
    func records4K180WithCameraCutAndSound() async throws {
        let previousBackend = unsafe RenderEngine.configurations.preferredBackend
        defer { unsafe RenderEngine.configurations.preferredBackend = previousBackend }
        unsafe RenderEngine.configurations.preferredBackend = .saga
        let root = try movieEditorFixtureDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        EditorComponentRegistry.registerBuiltIns()
        var scene = EditorSceneModel.default(projectName: "Cinematic")
        let first = scene.addEntity(preset: .camera)
        let second = scene.addEntity(preset: .camera)
        let speaker = scene.addEntity(name: "Bell")
        let firstIndex = try #require(scene.entities.firstIndex { $0.id == first.id })
        let secondIndex = try #require(scene.entities.firstIndex { $0.id == second.id })
        let speakerIndex = try #require(scene.entities.firstIndex { $0.id == speaker.id })
        let cameraKey = EditorBuiltInComponentType.camera
        scene.entities[firstIndex].components[cameraKey]?["backgroundColor"] = .object(["red": .double(1), "green": .double(0), "blue": .double(0), "alpha": .double(1)])
        scene.entities[secondIndex].components[cameraKey]?["backgroundColor"] = .object(["red": .double(0), "green": .double(0), "blue": .double(1), "alpha": .double(1)])
        scene.entities[speakerIndex].components[EditorBuiltInComponentType.audioSource] = ["source": .string("@res://bell.wav"), "spatializationEnabled": .bool(false)]
        var sound = SoundSpec()
        sound.voices = [SoundVoice(wave: .sine, frequency: 440, duration: 0.25)]
        try WAVWriter().encode(SoundSynth.render(sound)).write(to: root.appendingPathComponent("bell.wav"))
        var sequence = EditorCinematicSequence(name: "Camera cut", duration: 1)
        sequence.cuts = [.init(camera: first.id, time: 0), .init(camera: second.id, time: 0.5)]
        sequence.cues = [.init(kind: .sound, entity: speaker.id, time: 0.5)]
        scene.cinematics = [sequence]
        let file = root.appendingPathComponent("Scene.ascn")
        try JSONEncoder().encode(scene).write(to: file)
        let movie = EditorMovieMakerModel(projectURL: root)
        let profile = EditorMovieProfiles.Profile(format: .png, width: 3840, height: 2160, fps: 180)
        try movie.start(source: .scene(url: file, assets: root, runtime: nil), sequence: sequence, profile: profile, name: "cut")
        let clock = ContinuousClock()
        let start = clock.now
        while movie.isBusy, clock.now < start + .seconds(900) { try await Task.sleep(for: .milliseconds(50)) }
        if movie.isBusy { movie.cancel() }
        try #require(movie.phase == .completed, Comment(rawValue: movie.errorMessage ?? movie.statusText))
        #expect(movie.savedFrames == 180)
        let directory = try #require(movie.framesDirectory)
        let before = try Image(contentsOf: directory.appendingPathComponent("cut00000089.png"))
        let after = try Image(contentsOf: directory.appendingPathComponent("cut00000090.png"))
        #expect(before.width == 3840 && before.height == 2160)
        #expect(before.getPixel(x: 1920, y: 1080).red > 0.9)
        #expect(after.getPixel(x: 1920, y: 1080).blue > 0.9)
        let audio = try WAVReader().decode(Data(contentsOf: directory.appendingPathComponent("cut.wav")))
        #expect(audio.frameCount == 48_000 && audio.sampleRate == 48_000 && audio.channels == 2)
        #expect(audio.samples.prefix(47_990).allSatisfy { abs($0) < 0.001 })
        #expect(audio.samples.dropFirst(48_000).contains { abs($0) > 0.01 })
        print("4K/180 capture time: \(start.duration(to: clock.now))")
    }
}
