import AdaAudio
import Foundation
import Testing

@Suite("Speech recognition sessions")
struct SpeechRecognitionTests {
    private struct Provider: SpeechRecognitionProvider {
        var languages: [String] { ["en"] }
        var isAvailable: Bool { true }
        func start(language: String) async throws -> SpeechRecognitionSession {
            guard languages.contains(language) else { throw SpeechRecognitionError.unsupportedLanguage }
            return SpeechRecognitionSession(
                append: { chunk in chunk.frameCount == 1 ? "one" : "one two" },
                finish: { "One two." },
                cancel: {}
            )
        }
    }

    private func chunk(_ count: Int) -> AudioCaptureChunk {
        .init(format: .init(), frameCount: count, data: Data(count: 4 * count))
    }

    @Test func replacesPreviewsAndFinishesOnce() async throws {
        let session = try await Provider().start(language: "en")
        try await session.append(chunk(1))
        try await session.append(chunk(2))
        var iterator = session.previews.makeAsyncIterator()
        #expect(await iterator.next() == "one two")
        #expect(try await session.finish() == "One two.")
        #expect(await iterator.next() == nil)
        await #expect(throws: SpeechRecognitionError.closed) { try await session.finish() }
        await #expect(throws: SpeechRecognitionError.closed) { try await session.append(chunk(2)) }
    }

    @Test func invalidInputTerminatesSession() async throws {
        let session = try await Provider().start(language: "en")
        await #expect(throws: SpeechRecognitionError.invalidAudio) {
            try await session.append(.init(format: .init(), frameCount: 2, data: Data(count: 4)))
        }
        await #expect(throws: SpeechRecognitionError.closed) { try await session.finish() }
    }

    @Test func cancellationWinsDuringFinalization() async throws {
        let barrier = AsyncStream.makeStream(of: Void.self)
        let release = AsyncStream.makeStream(of: Void.self)
        let session = SpeechRecognitionSession(
            append: { _ in nil },
            finish: {
                barrier.continuation.yield()
                for await _ in release.stream { break }
                return "Late"
            },
            cancel: { release.continuation.finish() }
        )
        let task = Task { try await session.finish() }
        for await _ in barrier.stream { break }
        await session.cancel()
        await session.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
