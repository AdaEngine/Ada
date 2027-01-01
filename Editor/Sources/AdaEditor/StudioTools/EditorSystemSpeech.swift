#if os(Windows) || os(Linux)
import AdaEngine
import AdaScripting
import Foundation

/// One user-started, project-authorized take. There is no codec, executable
/// name, language map or worker message grammar in this host.
@MainActor
final class EditorSystemSpeech {
    typealias Value = AdaScriptSystemValue
    typealias Failure = SpeechRecognitionError
    private enum Phase { case starting, recording, finishing }
    private let session: EditorSystemSession
    private var phase: Phase = .starting
    private var continuation: CheckedContinuation<String?, any Error>?
    private var preview: String?
    private var deadline: Task<Void, Never>?
    private var closed = false

    private init(session: EditorSystemSession) {
        self.session = session
        session.invalidated = { [weak self] in self?.stop(CancellationError()) }
        session.speech = { [weak self] in try self?.respond(to: $0) }
        session.failed = { [weak self] _ in self?.stop(Failure.unavailable) }
    }

    static func open(
        _ item: EditorStudioExtensionStore.InventoryItem,
        model: EditorStudioExtensionViewModel,
        project: URL,
        language: String,
        canRecord: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> SpeechRecognitionSession {
        guard let speech = item.manifest.system?.speech, item.manifest.isSpeech,
              let system = item.manifest.system, let grant = model.systemGrant(item, project: project),
              model.speechRelease(in: project) == item, canRecord() else { throw Failure.unavailable }
        guard speech.languages.contains(language) else { throw Failure.unsupportedLanguage }
        let package = try await model.store.toolPackage(for: item)
        try Task.checkCancellation()
        guard model.systemGrant(item, project: project)?.generation == grant.generation,
              model.speechRelease(in: project) == item, canRecord() else { throw CancellationError() }
        let access = EditorSystemAccess(
            manifest: system,
            grant: grant,
            project: project,
            package: package.root,
            pluginID: item.id,
            signed: .init(store: model.store, item: item),
            isCurrent: {
                model.systemGrant(item, project: project)?.generation == grant.generation && model.speechRelease(in: project) == item && canRecord()
            },
            inUse: { _ in true }
        )
        let runtime = try AdaScriptToolRuntime(
            sources: package.verified.sources,
            schema: item.schema,
            grantedPermissions: item.schema.permissions,
            studioVersion: package.verified.studioVersion
        )
        let controller = EditorSystemSpeech(session: .init(runtime: runtime, access: access))
        do {
            try runtime.activate(requirePanel: false)
            let registrations = runtime.takeSystemRequests()
            guard registrations.count == 1, runtime.panels.isEmpty, let registration = registrations.first,
                  registration.operation == "speech.register",
                  registration.arguments == [.array(speech.languages.map(Value.string)), .string(speech.format)] else { throw Failure.unavailable }
            _ = try await controller.exchange(["status": .string("start"), "language": .string(language)])
            controller.phase = .recording
            let stream = EditorSystemPCMStream(controller: controller)
            return SpeechRecognitionSession(
                append: { try await stream.append($0) },
                finish: { try await stream.finish() },
                cancel: { Task { @MainActor in controller.stop(CancellationError()) } }
            )
        } catch {
            controller.stop(error)
            throw error
        }
    }

    func audio(_ data: Data) async throws -> String? {
        guard phase == .recording, !data.isEmpty, data.count <= 16_384, data.count.isMultiple(of: 4) else { throw Failure.invalidAudio }
        return try await exchange(["status": .string("audio"), "data": .bytes(data)])
    }

    func finish() async throws -> String {
        guard phase == .recording else { throw Failure.closed }
        phase = .finishing
        defer { stop() }
        guard let text = try await exchange(["status": .string("finish")]) else { throw Failure.unavailable }
        return text
    }

    private func exchange(_ request: [String: Value]) async throws -> String? {
        guard !closed, continuation == nil else { throw Failure.closed }
        try await session.access.check()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { pending in
                guard !closed, !Task.isCancelled else {
                    pending.resume(throwing: CancellationError())
                    return
                }
                preview = nil
                continuation = pending
                deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                    self?.stop(EditorSystemError.timeout)
                }
                do {
                    try session.runtime.deliverSpeechEvent(.object(request))
                    session.drain()
                } catch { stop(error) }
            }
        } onCancel: { Task { @MainActor in self.stop(CancellationError()) } }
    }

    private func respond(to commands: [AdaScriptSystemRequest]) throws {
        guard !closed, session.access.isCurrent(), let continuation else { throw Failure.closed }
        var done = false
        for command in commands {
            guard !done else { throw Failure.closed }
            switch command.operation {
            case "speech.ready" where phase != .finishing: done = true
            case "speech.preview" where phase == .recording, "speech.finish" where phase == .finishing:
                guard let text = command.arguments.first?.string, text.utf8.count <= 65_536,
                      !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .privateUse || $0.properties.generalCategory == .control }) else {
                    throw Failure.invalidAudio
                }
                preview = text
                done = phase == .finishing
            default: throw Failure.unavailable
            }
        }
        if done {
            deadline?.cancel()
            self.continuation = nil
            continuation.resume(returning: preview)
        }
    }

    private func stop(_ error: (any Error)? = nil) {
        guard !closed else {
            return
        }
        closed = true
        deadline?.cancel()
        if error != nil && !session.retired {
            // Cancel is advisory. Retire independently of script cooperation.
            try? session.runtime.deliverSpeechEvent(.object(["status": .string("cancel")]))
        }
        session.retire()
        session.runtime.deactivate()
        continuation?.resume(throwing: error ?? Failure.closed)
        continuation = nil
        preview = nil
    }
}

/// Convert the capture format away from the editor executor. Only the
/// negotiated PCM bytes for this take cross into the plugin.
private actor EditorSystemPCMStream {
    private var filter = EditorSpeechFilter()
    private let controller: EditorSystemSpeech

    init(controller: EditorSystemSpeech) { self.controller = controller }

    func append(_ chunk: AudioCaptureChunk) async throws -> String? {
        let samples = try filter.process(chunk)
        guard !samples.isEmpty else {
            return nil
        }
        return try await controller.audio(samples.withUnsafeBytes { Data($0) })
    }

    func finish() async throws -> String {
        let tail = filter.drain()
        if !tail.isEmpty { _ = try await controller.audio(tail.withUnsafeBytes { Data($0) }) }
        return try await controller.finish()
    }
}
#endif
