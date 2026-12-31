#if os(Windows) || os(Linux)
import AdaEngine
import Foundation

/// A windowed-sinc low-pass before decimation by three. Keep both phase and
/// history across reads. Remove the 30-frame delay, draining it exactly once.
struct EditorSpeechFilter {
    private static let coefficients: [Float] = {
        let cutoff = 6_800.0 / 48_000
        let taps = (-30...30).map { offset -> Double in
            let x = Double(offset) * .pi
            let sinc = offset == 0 ? 2 * cutoff : Foundation.sin(2 * cutoff * x) / x
            return sinc * (0.54 + 0.46 * Foundation.cos(x / 30))
        }
        let sum = taps.reduce(0, +)
        return taps.map { Float($0 / sum) }
    }()
    private var history = [Float](repeating: 0, count: 61)
    private var cursor = 0
    private var index = -30

    mutating func process(_ chunk: AudioCaptureChunk) throws -> [Float] {
        guard chunk.format == AudioCaptureFormat(), (1...12_288).contains(chunk.frameCount),
              chunk.data.count == chunk.frameCount * 4 else { throw SpeechRecognitionError.invalidAudio }
        var result: [Float] = []
        result.reserveCapacity(chunk.frameCount / 3 + 1)
        for sample in chunk.floatSamples {
            guard sample.isFinite else { throw SpeechRecognitionError.invalidAudio }
            feed(sample, into: &result)
        }
        return result
    }

    mutating func drain() -> [Float] {
        var result: [Float] = []
        for _ in 0..<30 { feed(0, into: &result) }
        return result
    }

    private mutating func feed(_ sample: Float, into result: inout [Float]) {
        history[cursor] = sample
        cursor = (cursor + 1) % history.count
        defer { index += 1 }
        guard index >= 0, index.isMultiple(of: 3) else {
            return
        }
        var value: Float = 0
        for (tap, weight) in Self.coefficients.enumerated() {
            value += weight * history[(cursor + tap) % history.count]
        }
        result.append(min(1, max(-1, value)))
    }
}

struct EditorSpeechProvider: SpeechRecognitionProvider {
    let executable: URL
    var languages: [String] { EditorSpeechExtension.languages }
    var isAvailable: Bool { FileManager.default.isExecutableFile(atPath: executable.path) }

    func start(language: String) async throws -> SpeechRecognitionSession {
        try await open(language: language).session
    }

    /// Studio holds its signed installation lease through process teardown.
    func open(language: String) async throws -> (session: SpeechRecognitionSession, worker: EditorSpeechWorker) {
        guard languages.contains(language) else { throw SpeechRecognitionError.unsupportedLanguage }
        guard isAvailable else { throw EditorSpeechWorker.Failure.launch }
        let worker: EditorSpeechWorker
        do {
            worker = try EditorSpeechWorker(executable: executable, language: language)
        } catch { throw EditorSpeechWorker.Failure.launch }
        do {
            let ready = try await worker.exchange(nil)
            guard ready == Data(#"{"ready":1}"#.utf8) else { throw EditorSpeechWorker.Failure.protocolViolation }
            let stream = EditorSpeechStream(worker: worker)
            let session = SpeechRecognitionSession(
                append: { try await stream.append($0) },
                finish: { try await stream.finish() },
                cancel: { worker.terminate() }
            )
            return (session, worker)
        } catch {
            await worker.stop()
            throw error
        }
    }
}

private actor EditorSpeechStream {
    private var filter = EditorSpeechFilter()
    private var transcript = EditorSpeechTranscript()
    private let worker: EditorSpeechWorker

    init(worker: EditorSpeechWorker) { self.worker = worker }

    func append(_ chunk: AudioCaptureChunk) async throws -> String? {
        let samples = try filter.process(chunk)
        guard !samples.isEmpty else {
            return nil
        }
        return try await send(samples)
    }

    private func send(_ samples: [Float]) async throws -> String? {
        let data = samples.withUnsafeBytes { Data($0) }
        let response = try await worker.exchange(data)
        return try transcript.receive(response)
    }

    func finish() async throws -> String {
        let tail = filter.drain()
        if !tail.isEmpty { _ = try await send(tail) }
        _ = try await send([])
        await worker.stop()
        return transcript.final
    }
}
#endif
