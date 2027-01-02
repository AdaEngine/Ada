@testable import AdaEditor
import Foundation
import Testing

@Suite("iPad TinyASR data release")
struct EditorTinyASRModelTests {
    @Test
    func rejectsUntrustedBytes() throws {
        for data in [Data(), Data("voice.exe".utf8), Data(repeating: 0, count: 42_000_001)] {
            #expect(throws: EditorTinyASRModels.Failure.invalidData) {
                try EditorTinyASRModels.decode(data)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_TINYASR_MODEL_ZIP"] != nil))
    func installAndRecheckDownloadedFiles() throws {
        let path = try #require(ProcessInfo.processInfo.environment["ADA_TINYASR_MODEL_ZIP"])
        let archive = try Data(contentsOf: URL(fileURLWithPath: path))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let models = EditorTinyASRModels(root: root)
        try models.install(archive)
        #expect(models.isInstalled)
        #expect(throws: (any Error).self) { try models.install(archive.dropLast()) }
        #expect(models.isInstalled)
        let file = models.directory.appendingPathComponent("silero_vad.onnx")
        var contents = try Data(contentsOf: file)
        contents[0] ^= 1
        try contents.write(to: file)
        #expect(!models.isInstalled, "A changed VAD must not be used")
        try models.install(archive)
        #expect(models.isInstalled)
        try models.remove()
        #expect(!models.isInstalled)
    }
}

#if canImport(CTinyASR)
import AdaEngine

@Suite("Native TinyASR session")
struct EditorTinyASRProviderTests {
    @Test(arguments: [44_100, 48_000, 16_000])
    func preservesTimeAcrossTaps(rate: Int) throws {
        var converter = try EditorSpeechPCM(sampleRate: Double(rate))
        var count = 0
        for offset in stride(from: 0, to: rate, by: 1_023) {
            let buffer = [Float](repeating: 0.25, count: min(rate - offset, 1_023))
            if let chunk = try converter.convert(buffer) {
                #expect(chunk.floatSamples.allSatisfy { abs($0 - 0.25) < 0.0001 })
                count += chunk.frameCount
            }
        }
        #expect(count == 16_000)
        #expect(throws: SpeechRecognitionError.self) { try converter.convert([.nan]) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_TINYASR_MODEL_ZIP"] != nil &&
                   ProcessInfo.processInfo.environment["ADA_TINYASR_16K_PCM"] != nil))
    func recognizesThroughTheSharedAPI() async throws {
        let environment = ProcessInfo.processInfo.environment
        let archive = try #require(environment["ADA_TINYASR_MODEL_ZIP"])
        let audio = try #require(environment["ADA_TINYASR_16K_PCM"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let models = EditorTinyASRModels(root: root)
        try models.install(Data(contentsOf: URL(fileURLWithPath: archive)))
        let provider: any SpeechRecognitionProvider = EditorTinyASRProvider(models: models)
        let session = try await provider.start(language: "en")
        let data = try Data(contentsOf: URL(fileURLWithPath: audio))
        for index in stride(from: 0, to: data.count, by: 4_096) {
            let buffer = data.subdata(in: index..<min(index + 4_096, data.count))
            try await session.append(AudioCaptureChunk(format: .init(sampleRate: 16_000), frameCount: buffer.count / 4, data: buffer))
        }
        let result = try await session.finish()
        #expect(result.lowercased().contains("bridge"))
    }
}
#endif
