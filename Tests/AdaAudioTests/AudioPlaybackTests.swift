@testable import AdaAudio
import Foundation
import miniaudio
import Testing

@Suite("Audio PCM playback")
struct AudioPlaybackTests {
    @Test("Playback reports completion without requiring a completion handler")
    func observesCompletionWithoutHandler() throws {
        let engine = try MiniAudioEngine(headless: true)
        let sound = try engine.makeSound(from: Self.wav())
        sound.start()
        #expect(sound.state == .playing)
        _ = unsafe try render(engine.engine, frames: 9_600)
        #expect(sound.state == .finished)
        sound.stop()
        #expect(sound.state == .stopped)
    }

    @Test("Headless engine can start and stop without an output device")
    func startsAndStopsWithoutDevice() throws {
        let engine = try MiniAudioEngine(headless: true)
        try engine.start()
        try engine.stop()
        try engine.start()
        #expect(unsafe ma_engine_get_device(engine.engine.enginePtr) == nil)
        try engine.stop()
    }

    @Test("Encoded WAV remains valid after its temporary bytes are released; copies have independent playback cursors")
    func decodesOwnedMemoryAndCopies() throws {
        let engine = unsafe try MiniAudioStorage(headless: true)
        func sound() throws -> any Sound { unsafe try MiniSound(from: Self.wav(), engine: engine) }
        let prototype = try sound()
        let first = try prototype.copy()
        first.start()
        let pcm = unsafe try render(engine, frames: 2400)
        #expect(pcm.contains { abs($0) > 0.05 })
        first.stop()
        let second = try prototype.copy()
        second.start()
        let copyPCM = unsafe try render(engine, frames: 2400)
        #expect(zip(pcm, copyPCM).allSatisfy { abs($0 - $1) < 0.001 })
        second.pause()
        #expect(second.state == .paused)
        second.stop()
        #expect(second.state == .stopped)
    }
    @Test("Vorbis plays from files and copied asset bytes")
    func vorbisPlayback() throws {
        let engine = try MiniAudioEngine(headless: true)
        let url = try #require(Bundle.module.url(forResource: "tone", withExtension: "ogg", subdirectory: "Fixtures"))
        do {
            let sound = try engine.makeSound(from: url)
            sound.start()
            let pcm = unsafe try render(engine.engine, frames: 4800)
            #expect(pcm.contains { abs($0) > 0.05 })
            sound.stop()
        } catch {
            Issue.record("Vorbis file playback failed: \(error)")
        }
        do {
            let prototype = try engine.makeSound(from: Data(contentsOf: url))
            let sound = try prototype.copy()
            sound.start()
            let pcm = unsafe try render(engine.engine, frames: 4800)
            #expect(pcm.contains { abs($0) > 0.05 })
            sound.stop()
        } catch {
            Issue.record("Vorbis memory playback failed: \(error)")
        }
    }

    @Test("Vorbis and WAV use the same spatial mixer and preserve mode on individual copies")
    func spatialDecoders() throws {
        let ogg = try #require(Bundle.module.url(forResource: "tone", withExtension: "ogg", subdirectory: "Fixtures"))
        for data in [Self.wav(), try Data(contentsOf: ogg)] {
            let engine = try MiniAudioEngine(headless: true)
            let prototype = try engine.makeSound(from: data)
            let spot = try prototype.copy()
            let flat = try prototype.copy()
            spot.position = [-4, 0, -2]
            flat.position = spot.position
            spot.spatializationEnabled = true
            #expect(!flat.spatializationEnabled && !prototype.spatializationEnabled)
            spot.start()
            let spatialPCM = unsafe try render(engine.engine, frames: 2048)
            spot.stop()
            flat.start()
            let flatPCM = unsafe try render(engine.engine, frames: 2048)
            let imbalance = stride(from: 0, to: spatialPCM.count, by: 2).reduce(Float.zero) {
                $0 + abs(spatialPCM[$1] - spatialPCM[$1 + 1])
            }
            #expect(imbalance > 1)
            #expect(flatPCM.contains { abs($0) > 0.05 })
            #expect(stride(from: 0, to: flatPCM.count, by: 2).allSatisfy {
                abs(flatPCM[$0] - flatPCM[$0 + 1]) < 0.001
            })
        }
    }

    @Test("Changing spatial mode preserves the playback cursor")
    func spatialModePreservesCursor() throws {
        let baseline = try MiniAudioEngine(headless: true)
        let reference = try baseline.makeSound(from: Self.wav())
        reference.start()
        _ = unsafe try render(baseline.engine, frames: 911)
        let expected = unsafe try render(baseline.engine, frames: 1024)

        let engine = try MiniAudioEngine(headless: true)
        let sound = try engine.makeSound(from: Self.wav())
        sound.position = [-2, 0, -1]
        sound.spatializationEnabled = true
        sound.start()
        _ = unsafe try render(engine.engine, frames: 911)
        sound.spatializationEnabled = false
        let actual = unsafe try render(engine.engine, frames: 1024)
        #expect(zip(expected.suffix(256), actual.suffix(256)).allSatisfy { abs($0 - $1) < 0.001 })
    }

    @Test("Invalid encoded data fails without leaving an initialized sound")
    func invalidData() throws {
        let engine = unsafe try MiniAudioStorage(headless: true)
        #expect(throws: (any Error).self) { unsafe try MiniSound(from: Data([1, 2, 3]), engine: engine) }
        #expect(throws: (any Error).self) { unsafe try MiniSound(from: Data(), engine: engine) }
        let url = try #require(Bundle.module.url(forResource: "tone", withExtension: "ogg", subdirectory: "Fixtures"))
        let ogg = try Data(contentsOf: url)
        let nativeEngine = try MiniAudioEngine(headless: true)
        #expect(throws: (any Error).self) { try nativeEngine.makeSound(from: ogg.dropLast()) }
        var damaged = ogg
        damaged[damaged.count - 1] ^= 1
        #expect(throws: (any Error).self) { try nativeEngine.makeSound(from: damaged) }
    }
    @Test("Sound owns the native engine until it finishes using it")
    func ownsEngine() throws {
        let sound: any Sound = try {
            let engine = unsafe try MiniAudioStorage(headless: true)
            return unsafe try MiniSound(from: Self.wav(), engine: engine)
        }()
        sound.start(); sound.stop()
        #expect(sound.state == .stopped)
    }
    @Test("Master volume scales rendered PCM and clamps negative values")
    func globalGainScalesOutput() throws {
        let engine = try MiniAudioEngine(headless: true)
        let sound = try engine.makeSound(from: Self.wav())
        sound.start()
        let full = unsafe try render(engine.engine, frames: 2400)
        sound.stop()
        engine.masterVolume = 0.5
        #expect(engine.masterVolume == 0.5)
        let restarted = try engine.makeSound(from: Self.wav())
        restarted.start()
        let half = unsafe try render(engine.engine, frames: 2400)
        restarted.stop()
        let fullPeak = full.map(abs).max() ?? 0
        let halfPeak = half.map(abs).max() ?? 0
        #expect(fullPeak > 0.05)
        #expect(abs(halfPeak - fullPeak * 0.5) < 0.01)
        engine.masterVolume = -3
        #expect(engine.masterVolume == 0)
    }

    @Test("A live source follows mixer gains and a replacement route without restarting")
    @MainActor func liveBusRoutingAndLevels() throws {
        let renderer = try OfflineAudioRenderer()
        let server = renderer.server
        var mixer = AudioMixerConfiguration.standard
        let resource = try AudioResource(data: Self.wav(), server: server)
        let playback = server.prepareAudio(resource).setLoop(true)
        playback.setBus("sfx")
        #expect(playback.unresolvedBus == "sfx")
        try server.configureMixer(mixer)
        playback.play()
        let original = try renderer.render(frameCount: 1024).map(abs).max() ?? 0
        #expect(original > 0.1)
        #expect((server.busLevels("sfx")?.left ?? 0) > 0.1)
        mixer.buses[2].settings.gainDecibels = -6
        try server.configureMixer(mixer)
        let reduced = try renderer.render(frameCount: 1024).map(abs).max() ?? 0
        #expect(abs(reduced / original - 0.5012) < 0.04)
        try mixer.removeBus("sfx", replacingWith: "ui")
        try server.configureMixer(mixer)
        _ = try renderer.render(frameCount: 1024)
        #expect(playback.isPlaying && playback.unresolvedBus == nil)
        #expect((server.busLevels("ui")?.left ?? 0) > 0.1)
    }

    @Test("A source pitch multiplier changes frequency at the production mixer output")
    @MainActor func playbackPitchChangesOutput() throws {
        let renderer = try OfflineAudioRenderer()
        let resource = try AudioResource(data: Self.wav(), server: renderer.server)
        let playback = renderer.server.prepareAudio(resource).setLoop(true)
        playback.pitchScale = 1.25
        playback.play()
        let pcm = try renderer.render(frameCount: 2400)
        var risingCrossings = 0
        for sample in stride(from: 2, to: pcm.count, by: 2) where pcm[sample - 2] <= 0 && pcm[sample] > 0 {
            risingCrossings += 1
        }
        #expect((26...29).contains(risingCrossings))
    }

    @Test func rejectsMixerCyclesBeforeChangingLiveConfiguration() throws {
        let engine = try MiniAudioEngine(headless: true)
        let server = AudioServer(engine: engine)
        let original = AudioMixerConfiguration.standard
        try server.configureMixer(original)
        var cycle = original
        cycle.buses[1].parent = "sfx"
        cycle.buses[2].parent = "music"
        #expect(throws: AudioMixerConfiguration.ValidationError.self) { try server.configureMixer(cycle) }
        #expect(server.mixerConfiguration == original)
    }
    private func render(_ engine: MiniAudioStorage, frames: Int) throws -> [Float] {
        var pcm = [Float](repeating: 0, count: frames * 2)
        var read: ma_uint64 = 0
        let result = unsafe pcm.withUnsafeMutableBufferPointer { ma_engine_read_pcm_frames(engine.enginePtr, $0.baseAddress, ma_uint64(frames), &read) }
        #expect(result == MA_SUCCESS)
        #expect(read == ma_uint64(frames))
        return pcm
    }
    static func wav() -> Data {
        let count = 4800
        var data = Data()
        func u16(_ value: UInt16) { data.append(UInt8(truncatingIfNeeded: value)); data.append(UInt8(truncatingIfNeeded: value >> 8)) }
        func u32(_ value: UInt32) { u16(UInt16(truncatingIfNeeded: value)); u16(UInt16(truncatingIfNeeded: value >> 16)) }
        data.append(contentsOf: "RIFF".utf8); u32(UInt32(36 + count * 2)); data.append(contentsOf: "WAVEfmt ".utf8)
        u32(16); u16(1); u16(1); u32(48000); u32(96000); u16(2); u16(16)
        data.append(contentsOf: "data".utf8); u32(UInt32(count * 2))
        for frame in 0..<count { u16(UInt16(bitPattern: Int16(sin(Double(frame) * 2 * .pi * 440 / 48000) * 12000))) }
        return data
    }
}
