import AdaEngine
import Foundation
import Math
import Testing

@testable import AdaEditor

@MainActor
@Suite struct CinematicSequenceTests {
    @Test func sequenceSurvivesSceneSave() throws {
        let content = """
        {
          "format": "ada.scene",
          "schemaVersion": 1,
          "scene": {"id": "castle", "name": "Castle"},
          "entities": [],
          "cinematics": [{"version": 1, "id": "take", "name": "Approach", "duration": 8, "poses": [], "cuts": [], "cues": []}]
        }
        """
        let scene = try EditorSceneModel.decode(from: content)
        let saved = try scene.encodedYAML(updatingEntitiesFrom: scene, in: content)
        let object = try #require(JSONSerialization.jsonObject(with: Data(saved.utf8)) as? [String: Any])
        let sequences = try #require(object["cinematics"] as? [[String: Any]])
        #expect(sequences.first?["name"] as? String == "Approach")
    }

    @Test func cameraMoveUsesFirstCameraUntilTheCutAndHoldsTheLens() throws {
        var sequence = EditorCinematicSequence(name: "Gate", duration: 8)
        sequence.poses = [
            .init(camera: "wide", time: 0, position: .zero, rotation: .identity, fieldOfView: 48),
            .init(camera: "wide", time: 4, position: Vector3(8, 0, 0), rotation: .identity)
        ]
        sequence.cuts = [.init(camera: "close", time: 4)]
        #expect(sequence.sample(at: 0)?.camera == "wide")
        let frame = try #require(sequence.sample(at: 2))
        #expect(frame.pose?.position.x == 4 && frame.pose?.fieldOfView == 48)
        #expect(sequence.sample(at: 3.999)?.camera == "wide")
        #expect(sequence.sample(at: 4)?.camera == "close")
    }

    @Test func frameIntervalsDeliverEveryCueInOrderIncludingTheLastFrame() {
        var sequence = EditorCinematicSequence(name: "Gate", duration: 1)
        sequence.cues = [
            .init(id: "start", kind: .show, entity: "gate", time: 0),
            .init(id: "show", kind: .show, entity: "gate", time: 0.99),
            .init(id: "bell", kind: .sound, entity: "bell", time: 0.99)
        ]
        let cues = (0..<30).flatMap { frame in sequence.cues(from: Double(frame) / 30, before: Double(frame + 1) / 30) }
        #expect(cues.map(\.id) == ["start", "show", "bell"])
    }

    @Test func onlyAnExplicitOverlayCanCompositeOverTheSelectedShot() {
        var overlay = Camera()
        #expect(!EditorCinematicPlayback.isOverlay(overlay, isShot: false))
        overlay.clearFlags = .depthBuffer
        #expect(EditorCinematicPlayback.isOverlay(overlay, isShot: false))
        #expect(!EditorCinematicPlayback.isOverlay(overlay, isShot: true))
    }

    @Test func replayRestoresEffectsWithoutRecreatingTheScene() throws {
        let content = """
        {
          "format": "ada.scene",
          "schemaVersion": 1,
          "scene": {"id": "preview", "name": "Preview"},
          "entities": [{"id": "smoke", "name": "Smoke", "enabled": true, "components": {}}]
        }
        """
        let viewport = EditorSceneViewportModel()
        let world = World(name: "Cinematic replay")
        viewport.sceneModel = try EditorSceneModel.decode(from: content)
        viewport.loadSceneWorld(world, onLoadingChanged: { _ in }, onLoaded: { _ in })
        let originalID = try #require(viewport.entitiesByEditorID["smoke"])
        let entity = try #require(world.getEntityByID(originalID))
        var emitter = ParticleEmitter3D()
        emitter.emissionRate = 4
        entity.components[ParticleEmitter3D.self] = emitter
        entity.components[Visibility.self] = .visible

        var sequence = EditorCinematicSequence(name: "Smoke")
        sequence.emissions = [
            .init(entity: "smoke", time: 0, rate: 4, size: 0.35),
            .init(entity: "smoke", time: 1, rate: 17, size: 2, burst: 8)
        ]
        sequence.cues = [.init(kind: .hide, entity: "smoke", time: 1)]
        var preview = EditorCinematicViewModel.Preview(documentID: "scene", sequence: sequence, time: 2, playbackID: UUID())
        try viewport.updateCinematicPreview(preview, assets: nil)
        #expect(entity.components[Visibility.self] == .hidden)
        #expect(entity.components[ParticleEmitter3D.self]?.burstRequest == 1)

        preview.playbackID = UUID()
        preview.time = 0
        try viewport.updateCinematicPreview(preview, assets: nil)
        #expect(viewport.entitiesByEditorID["smoke"] == originalID)
        let replayed = try #require(world.getEntityByID(originalID))
        #expect(replayed.components[Visibility.self] == .visible)
        #expect(replayed.components[ParticleEmitter3D.self]?.emissionRate == 4)

        preview.time = 2
        try viewport.updateCinematicPreview(preview, assets: nil)
        #expect(replayed.components[Visibility.self] == .hidden)
        #expect(replayed.components[ParticleEmitter3D.self]?.burstRequest == 1)
        try viewport.updateCinematicPreview(nil, assets: nil)
        #expect(viewport.entitiesByEditorID["smoke"] == originalID)
        #expect(replayed.components[Visibility.self] == .visible)
        #expect(replayed.components[ParticleEmitter3D.self]?.emissionRate == 4)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_MOVIE_ENCODER_TESTS"] == "1"))
    func encoderWritesBothPlayableFormatsWithoutOverwriting() async throws {
        let ffmpeg = EditorHostTools.executable("ffmpeg")
        let ffprobe = EditorHostTools.executable("ffprobe")
        try #require(FileManager.default.isExecutableFile(atPath: ffmpeg) && FileManager.default.isExecutableFile(atPath: ffprobe))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AdaMovieCodecs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let take = try JSONDecoder().decode(MovieRecording.self, from: Data("""
        {"framesPerSecond":30,"width":32,"height":16,"frameCount":3,"imagePattern":"frame%08d.png","audioFile":"frame.wav","audioSampleRate":48000,"status":"completed"}
        """.utf8))
        let image = Image(width: 32, height: 16, data: Data(repeating: 255, count: 32 * 16 * 4), format: .bgra8)
        for index in 0..<3 { try image.pngData().write(to: root.appendingPathComponent(String(format: "frame%08d.png", index))) }
        var sound = SoundSpec()
        sound.sampleRate = 48_000
        sound.voices = [SoundVoice(wave: .sine, frequency: 440, duration: 0.1)]
        let mono = try SoundSynth.render(sound).samples.prefix(4_800)
        let stereo = WAVAudio(sampleRate: 48_000, channels: 2, samples: mono.flatMap { [$0, $0] })
        try WAVWriter().encode(stereo).write(to: root.appendingPathComponent("frame.wav"))
        let encoder = EditorMovieEncoder()
        for format in [EditorMovieProfiles.Profile.Format.avi, .mp4] {
            let profile = EditorMovieProfiles.Profile(format: format, width: 32, height: 16, fps: 30)
            let movie = root.appendingPathComponent("take").appendingPathExtension(format.rawValue)
            try await encoder.preflight(profile, directory: root)
            try await encoder.encode(take, from: root, to: movie, profile: profile)
            let data = try Data(contentsOf: movie)
            #expect(!data.isEmpty)
            await #expect(throws: (any Error).self) { try await encoder.encode(take, from: root, to: movie, profile: profile) }
            #expect(try Data(contentsOf: movie) == data)
        }
    }
}
