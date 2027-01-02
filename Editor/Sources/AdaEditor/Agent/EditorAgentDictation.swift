#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Observation

struct EditorSpeechInsertion {
    let draft: String
    let range: Range<Int>
    let prefix: String
    let suffix: String

    init?(draft: String, range: Range<Int>) {
        guard range.lowerBound >= 0, range.upperBound <= draft.count else {
            return nil
        }
        let selection = draft.dropFirst(range.lowerBound).prefix(range.count)
        guard !selection.unicodeScalars.contains(where: { $0.properties.generalCategory == .privateUse }) else {
            return nil
        }
        self.draft = draft
        self.range = range
        prefix = String(draft.prefix(range.lowerBound))
        suffix = String(draft.dropFirst(range.upperBound))
    }

    func replacing(with speech: String) -> (text: String, caret: Int) {
        let trimmed = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (draft, range.upperBound)
        }
        var insertion = trimmed
        if let left = prefix.last, !left.isWhitespace, !"([{«".contains(left),
           let first = trimmed.first, !".,!?)]}»".contains(first) { insertion = " " + insertion }
        let leading = prefix + insertion
        let separate = suffix.first.map { !$0.isWhitespace && !".,!?;:)]}»".contains($0) } ?? false
        return (leading + (separate ? " " : "") + suffix, leading.count)
    }
}

/// A take owns the microphone only for the life of one visible, focused draft.
@Observable
@MainActor
final class EditorAgentDictation {
    enum Phase { case idle, preparing, listening, finishing }
    private static let preference = "AdaEditor.Dictation.Language"
    private static weak var owner: EditorAgentDictation?
    private let extensions = EditorStudioExtensionViewModel()
    private(set) var phase: Phase = .idle
    private(set) var preview = ""
    private(set) var seconds = 0
    private(set) var level: Float = 0
    private(set) var message: String?
    private(set) var needsPackage = false
    private(set) var focusRevision = 0
    var language: String {
        didSet { UserDefaults.standard.set(language, forKey: Self.preference) }
    }
    var active: Bool { phase != .idle }

    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var capture: AudioCaptureSession?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private weak var recordingWindow: UIWindow?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.preference)
        language = saved.flatMap { EditorSystemManifest.validID($0) ? $0 : nil }
            ?? (EditorLocalization.shared.language == .russian ? "ru" : "en")
    }

    func languages(in project: URL?) -> [String] {
        if let project, let item = extensions.speechRelease(in: project) {
            return item.manifest.system?.speech?.languages ?? EditorSpeechExtension.languages
        }
        return [language]
    }

    func language(in project: URL?) -> String {
        let options = languages(in: project)
        return options.contains(language) ? language : options.first ?? language
    }

    func start(_ model: EditorAgentViewModel, window: UIWindow? = UIWindowManager.shared?.activeWindow) {
        guard !active, !model.isSending, !model.isSubmittingA2UI, let project = model.projectURL,
              let session = model.activeSessionID, let window, window.isActive else { return }
        needsPackage = false
        message = nil
        guard Self.owner == nil else {
            message = "Another window is using the microphone."
            return
        }
        guard let edit = EditorSpeechInsertion(draft: model.prompt, range: model.promptInsertionRange) else {
            message = "Move the cursor outside the attachment to dictate."
            return
        }
        let id = UUID()
        generation = id
        Self.owner = self
        recordingWindow = window
        window.onResignActive = { [weak self] in self?.cancel() }
        EditorStudioExtensionViewModel.onSpeechRevoked = { [weak self] revoked in
            if revoked == nil || revoked == project { self?.cancel() }
        }
        phase = .preparing
        preview = edit.draft
        seconds = 0
        level = 0
        model.dismissCompletions()
        model.dismissPromptSuggestions()
        let store = EditorStudioExtensionStore.shared
        task = Task { [weak model, weak window] in
            defer { if generation == id { reset() } }
            do {
                await extensions.reload()
                try Task.checkCancellation()
                guard generation == id, window?.isActive == true else {
                    return
                }
                guard let item = extensions.speechRelease(in: project) else {
                    needsPackage = !extensions.inventory.contains { $0.manifest.isSpeech }
                    message = needsPackage ? "Install a speech provider to dictate." : "Select a speech provider in Studio Tools."
                    return
                }
                let language = self.language(in: project)
                self.language = language
                let canRecord: @MainActor @Sendable () -> Bool = { [weak model, weak window, self] in
                    generation == id && window?.isActive == true && model?.activeSessionID == session
                        && model?.projectURL == project && model?.isSending == false && model?.prompt.utf8.elementsEqual(edit.draft.utf8) == true
                        && extensions.speechRelease(in: project)?.grant == item.grant
                }
                monitor = Task {
                    while !Task.isCancelled, generation == id {
                        guard canRecord(), (try? await store.isActive(item)) == true else {
                            if generation == id { cancel() }
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                }
                let text: String
                if item.manifest.system != nil {
                    let recognizer = try await EditorSystemSpeech.open(item, model: extensions, project: project, language: language, canRecord: canRecord)
                    text = try await recognize(session: recognizer, edit: edit, item: item, id: id, canRecord: canRecord)
                } else {
                    text = try await store.withWorker(for: item) { [self] executable in
                        try Task.checkCancellation()
                        guard await canRecord() else { throw CancellationError() }
                        let legacy = try await EditorSpeechProvider(executable: executable).open(language: language)
                        do {
                            return try await recognize(session: legacy.session, edit: edit, item: item, id: id, canRecord: canRecord)
                        } catch {
                            await legacy.worker.stop()
                            throw error
                        }
                    }
                }
                guard try await store.isActive(item), generation == id, window?.isActive == true,
                      extensions.speechRelease(in: project)?.grant == item.grant,
                      let model, model.activeSessionID == session, model.projectURL == project,
                      model.prompt.utf8.elementsEqual(edit.draft.utf8), !model.isSending else { return }
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    message = "No speech detected. Try again."
                    return
                }
                reset()
                model.applyDictation(text, to: edit)
            } catch {
                if generation == id, !Task.isCancelled, !(error is CancellationError) {
                    message = Self.explanation(for: error)
                }
            }
        }
    }

    func finish() {
        guard phase == .listening, let capture else {
            return
        }
        phase = .finishing
        do {
            try capture.stop()
            self.capture = nil
        } catch {
            cancel()
            message = Self.explanation(for: error)
        }
    }

    func cancel() {
        task?.cancel()
        if active { reset() }
        message = nil
        needsPackage = false
    }

    private func reset() {
        generation = UUID()
        monitor?.cancel()
        monitor = nil
        try? capture?.stop()
        capture = nil
        task = nil
        if Self.owner === self {
            recordingWindow?.onResignActive = nil
            recordingWindow = nil
            EditorStudioExtensionViewModel.onSpeechRevoked = nil
            Self.owner = nil
        }
        phase = .idle
        preview = ""
        focusRevision &+= 1
    }

    private func recognize(
        session: SpeechRecognitionSession,
        edit: EditorSpeechInsertion,
        item: EditorStudioExtensionStore.InventoryItem,
        id: UUID,
        canRecord: @MainActor @Sendable () -> Bool
    ) async throws -> String {
        do {
            guard try await EditorStudioExtensionStore.shared.isActive(item), canRecord() else {
                throw CancellationError()
            }
            try Task.checkCancellation()
            guard generation == id, let server = AudioServer.shared else { throw SpeechRecognitionError.unavailable }
            let mic = try server.makeMicrophoneCapture()
            try mic.start()
            capture = mic
            phase = .listening
            let start = ContinuousClock.now
            var lastInput = start
            let updates = Task {
                for await text in session.previews where generation == id {
                    preview = edit.replacing(with: text).text
                }
            }
            defer { updates.cancel() }
            while canRecord() {
                try Task.checkCancellation()
                guard mic.droppedFrameCount == 0 else { throw SpeechRecognitionError.invalidAudio }
                if let chunk = mic.readChunk(maxFrames: 4_800) {
                    lastInput = .now
                    seconds = Int(start.duration(to: lastInput).components.seconds)
                    level = min(1, (chunk.floatSamples.map { abs($0) }.max() ?? 0) * 3)
                    try await session.append(chunk)
                } else if phase == .finishing {
                    return try await session.finish()
                } else {
                    guard lastInput.duration(to: .now) < .seconds(2) else { throw AudioCaptureError.unsupported }
                    try await Task.sleep(for: .milliseconds(35))
                }
            }
            throw CancellationError()
        } catch {
            if generation == id {
                try? capture?.stop()
                capture = nil
            }
            await session.cancel()
            throw error
        }
    }

    private static func explanation(for error: any Error) -> String {
        if let captureError = error as? AudioCaptureError {
            if captureError == .permissionDenied {
                return "Allow microphone access in system settings."
            }
            return "Check the microphone and the system input device."
        }
        if let failure = error as? EditorSpeechWorker.Failure, case .launch = failure {
            return "Cannot launch the speech provider. Check execution permissions."
        }
        if error as? SpeechRecognitionError == .invalidAudio {
            return "Audio was interrupted. Try again."
        }
        return "Dictation failed. Check the speech provider and try again."
    }
}
#endif
