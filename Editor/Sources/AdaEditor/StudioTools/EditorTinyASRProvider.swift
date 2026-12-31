#if canImport(CTinyASR)
import AdaEngine
import CTinyASR
import Foundation

/// This module is linked only in the Studio build prepared with the static XCFramework.
struct EditorTinyASRProvider: SpeechRecognitionProvider {
    let models: EditorTinyASRModels
    var languages: [String] { ["en", "ru", "uk"] }
    var isAvailable: Bool { models.isInstalled }

    @concurrent
    func start(language: String) async throws -> SpeechRecognitionSession {
        guard languages.contains(language) else { throw SpeechRecognitionError.unsupportedLanguage }
        try Task.checkCancellation()
        guard isAvailable else { throw SpeechRecognitionError.unavailable }
        let take = try NativeTake(directory: models.directory, language: language)
        try Task.checkCancellation()
        return SpeechRecognitionSession(
            append: { try await take.append($0) },
            finish: { try await take.finish() },
            cancel: { Task { await take.close() } }
        )
    }

    private actor NativeTake {
        // The native session borrows its model. Keep both confined to this actor
        // and destroy the session before freeing the model on every exit path.
        private final class Handles {
            let model: OpaquePointer
            let session: OpaquePointer

            init(directory: URL, language: String) throws {
                let speech = directory.appendingPathComponent("en-ru-uk.tzf").path
                let vad = directory.appendingPathComponent("silero_vad.onnx").path
                guard let model = tinyasr_load_file(speech, vad, nil, 0) else {
                    throw SpeechRecognitionError.unavailable
                }
                guard let session = tinyasr_session_new(model, language, nil, 0, 0, nil, 0) else {
                    tinyasr_free(model)
                    throw SpeechRecognitionError.unsupportedLanguage
                }
                self.model = model
                self.session = session
            }

            deinit {
                tinyasr_session_free(session)
                tinyasr_free(model)
            }
        }

        private var handles: Handles?
        private var transcript = EditorSpeechTranscript()

        init(directory: URL, language: String) throws {
            handles = try Handles(directory: directory, language: language)
        }

        func append(_ chunk: AudioCaptureChunk) throws -> String? {
            guard let handles else { throw SpeechRecognitionError.closed }
            guard chunk.format == AudioCaptureFormat(sampleRate: 16_000), chunk.frameCount <= 16_384 else {
                throw SpeechRecognitionError.invalidAudio
            }
            let samples = chunk.floatSamples
            guard samples.allSatisfy(\.isFinite) else { throw SpeechRecognitionError.invalidAudio }
            let bytes = samples.withUnsafeBufferPointer {
                tinyasr_session_push(handles.session, $0.baseAddress, $0.count)
            }
            return try receive(bytes)
        }

        func finish() throws -> String {
            guard let handles else { throw SpeechRecognitionError.closed }
            defer { close() }
            _ = try receive(tinyasr_session_finish(handles.session))
            return transcript.final
        }

        private func receive(_ bytes: UnsafePointer<CChar>?) throws -> String? {
            // The returned C string is invalidated on the next push or finish.
            guard let bytes, let text = String(validatingCString: bytes) else {
                throw SpeechRecognitionError.invalidAudio
            }
            return try transcript.receive(Data(text.utf8))
        }

        func close() { handles = nil }
    }
}
/// Carry fractional sample boundaries across taps, integrating over each 16 kHz
/// output interval. A tap boundary never inserts silence or drops a frame.
struct EditorSpeechPCM {
    private let rate: Int
    private var filled = 0
    private var accumulated: Float = 0

    init(sampleRate: Double) throws {
        guard (8_000...192_000).contains(sampleRate), sampleRate.rounded() == sampleRate else {
            throw SpeechRecognitionError.invalidAudio
        }
        rate = Int(sampleRate)
    }

    mutating func convert(_ samples: [Float]) throws -> AudioCaptureChunk? {
        guard samples.count <= 8_192 else { throw SpeechRecognitionError.invalidAudio }
        var result: [Float] = []
        result.reserveCapacity(1 + samples.count * 16_000 / rate)
        for sample in samples {
            guard sample.isFinite else { throw SpeechRecognitionError.invalidAudio }
            var remaining = 16_000
            while remaining > 0 {
                let weight = min(rate - filled, remaining)
                accumulated += sample * Float(weight)
                filled += weight
                remaining -= weight
                if filled == rate {
                    result.append(accumulated / Float(rate))
                    accumulated = 0
                    filled = 0
                }
            }
        }
        guard !result.isEmpty else {
            return nil
        }
        return AudioCaptureChunk(
            format: AudioCaptureFormat(sampleRate: 16_000),
            frameCount: result.count,
            data: result.withUnsafeBytes { Data($0) }
        )
    }
}

#endif
