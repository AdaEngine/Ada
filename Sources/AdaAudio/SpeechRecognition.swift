import Foundation

/// A host chooses the recognizer and separately owns any microphone it opens.
public protocol SpeechRecognitionProvider: Sendable {
    var isAvailable: Bool { get }
    var languages: [String] { get }
    func start(language: String) async throws -> SpeechRecognitionSession
}

public enum SpeechRecognitionError: Error, Equatable, Sendable {
    case unavailable
    case unsupportedLanguage
    case invalidAudio
    case busy
    case closed
}

/// Consumes ordered PCM chunks. Each preview replaces the entire previous preview.
/// Call finish once for the complete text, or cancel to abandon the take.
public actor SpeechRecognitionSession {
    nonisolated public let previews: AsyncStream<String>
    private let updates: AsyncStream<String>.Continuation
    private let write: @Sendable (AudioCaptureChunk) async throws -> String?
    private let flush: @Sendable () async throws -> String
    private let discard: @Sendable () -> Void
    private enum State { case open, writing, finishing, closed }
    private var state = State.open

    /// The provider's cancel operation must unblock pending I/O and be safe to repeat.
    /// The finish operation must release its resources on success.
    public init(
        append: @escaping @Sendable (AudioCaptureChunk) async throws -> String?,
        finish: @escaping @Sendable () async throws -> String,
        cancel: @escaping @Sendable () -> Void
    ) {
        (previews, updates) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .bufferingNewest(1))
        write = append
        flush = finish
        discard = cancel
    }

    deinit {
        if state != .closed { discard() }
        updates.finish()
    }

    /// Await each append before sending more data. Concurrent writes are rejected.
    public func append(_ chunk: AudioCaptureChunk) async throws {
        try requireOpen()
        guard chunk.format.channels == 1, chunk.format.sampleRate > 0,
              chunk.frameCount > 0, chunk.frameCount <= Int.max / MemoryLayout<Float>.size,
              chunk.data.count == chunk.frameCount * MemoryLayout<Float>.size else {
            cancel()
            throw SpeechRecognitionError.invalidAudio
        }
        state = .writing
        do {
            try Task.checkCancellation()
            let preview = try await withTaskCancellationHandler {
                try await write(chunk)
            } onCancel: { [discard] in discard() }
            try Task.checkCancellation()
            guard state == .writing else { throw CancellationError() }
            state = .open
            if let preview { updates.yield(preview) }
        } catch {
            let cancelled = state == .closed || Task.isCancelled
            cancel()
            if cancelled { throw CancellationError() }
            throw error
        }
    }

    public func finish() async throws -> String {
        try requireOpen()
        state = .finishing
        do {
            try Task.checkCancellation()
            let text = try await withTaskCancellationHandler {
                try await flush()
            } onCancel: { [discard] in discard() }
            try Task.checkCancellation()
            guard state == .finishing else { throw CancellationError() }
            state = .closed
            updates.finish()
            return text
        } catch {
            let cancelled = state == .closed || Task.isCancelled
            cancel()
            if cancelled { throw CancellationError() }
            throw error
        }
    }

    public func cancel() {
        guard state != .closed else {
            return
        }
        state = .closed
        discard()
        updates.finish()
    }

    private func requireOpen() throws {
        guard state == .open else {
            throw state == .closed ? SpeechRecognitionError.closed : SpeechRecognitionError.busy
        }
    }
}
