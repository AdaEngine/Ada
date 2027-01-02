#if os(iOS) || os(visionOS)
#if os(iOS) && canImport(CTinyASR)
import AdaEngine
#endif
import AVFAudio
import Foundation
import Observation
import Speech
import UIKit

@Observable
@MainActor
final class MobileEditorPromptDictation {
    private(set) var isStarting = false
    private(set) var isRecording = false
    /// True while the on-device language model is being fetched for the first dictation.
    private(set) var isPreparingModel = false
    private(set) var audioLevel: Float = 0
    private(set) var errorMessage: String?

    #if os(iOS) && canImport(CTinyASR)
    private static weak var owner: MobileEditorPromptDictation?
    private var routeObserver: NSObjectProtocol?
    private var audioQueue: AsyncThrowingStream<[Float], Error>.Continuation?
    private var nativeSession: SpeechRecognitionSession?
    private(set) var partialText = ""
    var commitApple: (@MainActor (String) -> Void)?
    func previewApple(_ text: String) { partialText = text }

    private func completeApple() {
        let deliver = commitApple
        let text = partialText
        stop()
        deliver?(text)
    }
    private(set) var isFinishing = false
    #endif

    private let audioEngine = AVAudioEngine()
    private var audioSink: MobileEditorDictationAudioSink?
    private var recognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var startTask: Task<Void, Never>?
    private var sessionID = UUID()
    private var hasAudioTap = false
    private var hasAudioSession = false
    private var analyzer: MobileEditorAnalyzerHandle?
    private var interruptionObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?

    func start(initialText: String = "", onTranscript: @escaping @MainActor (String) -> Void) {
        stop()
        #if os(iOS) && canImport(CTinyASR)
        guard acquireMicrophone() else {
            return
        }
        #endif
        errorMessage = nil
        isStarting = true
        let id = sessionID
        startTask = Task { @MainActor [weak self] in
            let authorization = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { @Sendable status in
                    continuation.resume(returning: status)
                }
            }
            guard let self, !Task.isCancelled, self.sessionID == id else {
                return
            }
            guard authorization == .authorized else {
                self.fail("Allow Speech Recognition in Settings to dictate a prompt.")
                return
            }
            let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
            guard !Task.isCancelled, self.sessionID == id else {
                return
            }
            guard microphoneAllowed else {
                self.fail("Allow Microphone access in Settings to dictate a prompt.")
                return
            }
            let deliver: @MainActor (String) -> Void = { transcript in
                onTranscript(initialText.isEmpty ? transcript : initialText + " " + transcript)
            }
            do {
                if #available(iOS 26.0, visionOS 26.0, *), try await self.beginAnalyzerRecognition(id: id, onTranscript: deliver) {
                    return
                }
                guard !Task.isCancelled, self.sessionID == id else {
                    return
                }
                try self.beginRecognition(id: id, onTranscript: deliver)
            } catch {
                self.fail(error.localizedDescription)
            }
        }
    }

    /// Ends capture but lets the recognizer flush buffered audio, so the last words still arrive.
    func finish() {
        #if os(iOS) && canImport(CTinyASR)
        guard !isFinishing else {
            return
        }
        if let audioQueue, isRecording {
            isFinishing = true
            isRecording = false
            audioEngine.stop()
            if hasAudioTap { audioEngine.inputNode.removeTap(onBus: 0) }
            hasAudioTap = false
            audioLevel = 0
            audioQueue.finish()
            return
        }
        if commitApple != nil && isRecording {
            isFinishing = true
            if analyzer == nil {
                let id = sessionID
                audioEngine.stop()
                if hasAudioTap { audioEngine.inputNode.removeTap(onBus: 0) }
                hasAudioTap = false
                isRecording = false
                audioLevel = 0
                audioSink?.finish()
                startTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(4))
                    guard let self, self.sessionID == id else {
                        return
                    }
                    self.completeApple()
                }
                return
            }
        }
        #endif
        guard let analyzer, isRecording else {
            stop()
            return
        }
        let id = sessionID
        audioEngine.stop()
        if hasAudioTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasAudioTap = false
        }
        isRecording = false
        audioLevel = 0
        startTask = Task { @MainActor [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await analyzer.finish() }
                group.addTask { try? await Task.sleep(for: .seconds(4)) }
                await group.next()
                group.cancelAll()
            }
            guard let self, self.sessionID == id else {
                return
            }
            #if os(iOS) && canImport(CTinyASR)
            self.completeApple()
            #else
            self.stop()
            #endif
        }
    }

    func stop() {
        sessionID = UUID()
        startTask?.cancel()
        startTask = nil
        analyzer?.cancel()
        analyzer = nil
        audioEngine.stop()
        if hasAudioTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasAudioTap = false
        }
        #if os(iOS) && canImport(CTinyASR)
        if Self.owner === self {
            Self.owner = nil
            MobileEditorVoiceInput.shared.capturing = false
        }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        routeObserver = nil
        audioQueue?.finish()
        audioQueue = nil
        if let nativeSession { Task { await nativeSession.cancel() } }
        nativeSession = nil
        commitApple = nil
        partialText = ""
        isFinishing = false
        #endif
        audioSink?.finish()
        recognitionTask?.cancel()
        recognitionTask = nil
        audioSink = nil
        recognizer = nil
        if hasAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            hasAudioSession = false
        }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        interruptionObserver = nil
        backgroundObserver = nil
        isStarting = false
        isRecording = false
        isPreparingModel = false
        audioLevel = 0
    }

    /// Returns false when the device has no on-device model for the locale (or it cannot be
    /// installed), so the caller falls back to `SFSpeechRecognizer`.
    @available(iOS 26.0, visionOS 26.0, *)
    private func beginAnalyzerRecognition(id: UUID, onTranscript: @escaping @MainActor (String) -> Void) async throws -> Bool {
        let session: MobileEditorSpeechAnalyzerSession?
        do {
            session = try await MobileEditorSpeechAnalyzerSession.prepare(locale: .autoupdatingCurrent) {
                self.isPreparingModel = true
            }
        } catch {
            isPreparingModel = false
            return false
        }
        isPreparingModel = false
        guard let session else {
            return false
        }
        guard !Task.isCancelled, sessionID == id else {
            return true
        }
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true)
        hasAudioSession = true

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("The microphone is unavailable on this device.")
            return true
        }
        let handle = session.start(
            onText: { [weak self] text in
                guard let self, self.sessionID == id else {
                    return
                }
                onTranscript(text)
            },
            onFailure: { [weak self] message in
                guard let self, self.sessionID == id else {
                    return
                }
                self.fail(message)
            }
        )
        analyzer = handle
        let append = handle.append
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            let level = append(buffer)
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == id else {
                    return
                }
                self.audioLevel = level
            }
        }
        hasAudioTap = true
        audioEngine.prepare()
        try audioEngine.start()
        isStarting = false
        isRecording = true
        interruptionObserver = stopOnNotification(AVAudioSession.interruptionNotification)
        backgroundObserver = stopOnNotification(UIApplication.willResignActiveNotification)
        return true
    }

    private func beginRecognition(id: UUID, onTranscript: @escaping @MainActor (String) -> Void) throws {
        guard let recognizer = SFSpeechRecognizer(locale: .autoupdatingCurrent), recognizer.isAvailable else {
            fail("Speech recognition is unavailable. Try again later.")
            return
        }
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true)
        hasAudioSession = true

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("The microphone is unavailable on this device.")
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        self.recognizer = recognizer
        let sink = MobileEditorDictationAudioSink(request: request)
        audioSink = sink
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            let level = sink.append(buffer)
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == id else {
                    return
                }
                self.audioLevel = level
            }
        }
        hasAudioTap = true
        recognitionTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let errorMessage = error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == id else {
                    return
                }
                if let transcript { onTranscript(transcript) }
                if let errorMessage {
                    self.fail(errorMessage)
                } else if isFinal {
                    #if os(iOS) && canImport(CTinyASR)
                    self.completeApple()
                    #else
                    self.stop()
                    #endif
                }
            }
        }
        audioEngine.prepare()
        try audioEngine.start()
        isStarting = false
        isRecording = true
        interruptionObserver = stopOnNotification(AVAudioSession.interruptionNotification)
        backgroundObserver = stopOnNotification(UIApplication.willResignActiveNotification)
    }

    private func stopOnNotification(_ name: Notification.Name) -> NSObjectProtocol {
        let id = sessionID
        return NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == id else {
                    return
                }
                self.stop()
            }
        }
    }

    private func fail(_ message: String) {
        stop()
        errorMessage = message
    }
}

#if os(iOS) && canImport(CTinyASR)
extension MobileEditorPromptDictation {
    func startTinyASR(
        _ models: EditorTinyASRModels, language: String, onFinal: @escaping @MainActor (String) -> Void
    ) {
        stop()
        guard acquireMicrophone() else {
            return
        }
        errorMessage = nil
        isStarting = true
        let id = sessionID
        startTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            do {
                let recognizer = try await EditorTinyASRProvider(models: models).start(language: language)
                guard self.sessionID == id, !Task.isCancelled else {
                    await recognizer.cancel()
                    return
                }
                self.nativeSession = recognizer
                let allowed = await AVAudioApplication.requestRecordPermission()
                guard self.sessionID == id, !Task.isCancelled else {
                    return
                }
                guard allowed else {
                    self.fail(L10n.tr("Allow Microphone access in Settings to dictate a prompt."))
                    return
                }
                guard UIApplication.shared.applicationState == .active else {
                    self.stop()
                    return
                }
                let (stream, rate) = try self.captureTinyASR()
                let preview = Task { @MainActor [weak self] in
                    for await text in recognizer.previews {
                        guard let self, self.sessionID == id else {
                            return
                        }
                        self.partialText = text
                    }
                }
                defer { preview.cancel() }
                let text = try await Self.recognize(stream, rate: rate, session: recognizer) { level in
                    guard self.sessionID == id else {
                        return
                    }
                    self.audioLevel = level
                }
                guard self.sessionID == id, !Task.isCancelled, self.isFinishing else {
                    return
                }
                self.stop()
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.errorMessage = L10n.tr("No speech detected. Tap the bubble to try again.")
                } else {
                    onFinal(text)
                }
            } catch {
                guard self.sessionID == id else {
                    return
                }
                self.fail(L10n.tr("Offline dictation failed. Check the models and try again."))
            }
        }
    }

    private func acquireMicrophone() -> Bool {
        guard Self.owner == nil || Self.owner === self else {
            errorMessage = L10n.tr("Another window is using the microphone.")
            return false
        }
        guard MobileEditorVoiceInput.shared.percent == nil else {
            return false
        }
        MobileEditorVoiceSession.endPlayback()
        Self.owner = self
        MobileEditorVoiceInput.shared.capturing = true
        return true
    }

    private func captureTinyASR() throws -> (AsyncThrowingStream<[Float], Error>, Double) {
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true)
        hasAudioSession = true
        let node = audioEngine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
              (8_000...192_000).contains(format.sampleRate) else { throw SpeechRecognitionError.invalidAudio }
        let (stream, queue) = AsyncThrowingStream<[Float], Error>.makeStream(bufferingPolicy: .bufferingOldest(24))
        audioQueue = queue
        node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
            guard let samples = buffer.floatChannelData?.pointee, buffer.frameLength <= 8192 else {
                queue.finish(throwing: SpeechRecognitionError.invalidAudio)
                return
            }
            let copy = Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
            if case .dropped = queue.yield(copy) { queue.finish(throwing: SpeechRecognitionError.busy) }
        }
        hasAudioTap = true
        audioEngine.prepare()
        try audioEngine.start()
        isStarting = false
        isRecording = true
        interruptionObserver = stopOnNotification(AVAudioSession.interruptionNotification)
        backgroundObserver = stopOnNotification(UIApplication.willResignActiveNotification)
        routeObserver = stopOnNotification(AVAudioSession.routeChangeNotification)
        return (stream, format.sampleRate)
    }

    @concurrent
    private static func recognize(
        _ stream: AsyncThrowingStream<[Float], Error>,
        rate: Double,
        session: SpeechRecognitionSession,
        onLevel: @MainActor @Sendable (Float) -> Void
    ) async throws -> String {
        var converter = try EditorSpeechPCM(sampleRate: rate)
        for try await samples in stream {
            try Task.checkCancellation()
            if let chunk = try converter.convert(samples) {
                try await session.append(chunk)
                await onLevel(min(1, samples.reduce(Float.zero) { max($0, abs($1)) } * 3))
            }
        }
        try Task.checkCancellation()
        return try await session.finish()
    }
}
#endif

/// Speech receives buffers on the audio queue. The lock serializes all app-side
/// request mutations with MainActor teardown; buffers never cross a task boundary.
private final class MobileEditorDictationAudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) -> Float {
        lock.lock()
        defer { lock.unlock() }
        request?.append(buffer)
        // AVAudioEngine keeps this channel memory alive for the tap callback.
        guard let samples = unsafe buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            return 0
        }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += unsafe samples[index] * samples[index] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return rms.isFinite ? min(max(rms * 8, 0), 1) : 0
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        request?.endAudio()
        request = nil
    }
}
#endif
