import AdaScriptCompilerCore
import AdaScripting
import Foundation
import Synchronization

enum EditorSystemError: String, Error {
    case denied, missing, exists, io, limit, timeout, unsupported, invalid, closed
    case inUse, changed, encoding, cancelled, transport, response, credential, interrupted
    case malformed, mismatch, expired, bounds, readOnly, wrongType, crash, unavailable

    @MainActor var message: String {
        switch self {
        case .denied: return L10n.tr("The plugin does not have access to this resource.")
        case .missing: return L10n.tr("The requested file or folder is missing.")
        case .exists: return L10n.tr("The destination already exists. Choose a new name.")
        case .io: return L10n.tr("The plugin could not read or write the data.")
        case .limit: return L10n.tr("The plugin reached a resource limit.")
        case .timeout: return L10n.tr("The plugin operation timed out.")
        case .unsupported: return L10n.tr("This plugin operation is unavailable on this platform.")
        case .invalid: return L10n.tr("Check the plugin operation and its arguments.")
        case .closed: return L10n.tr("The plugin resource is closed.")
        case .inUse: return L10n.tr("The destination is in use. Save and close the document first.")
        case .changed: return L10n.tr("Plugin access changed. Review access again.")
        case .encoding: return L10n.tr("The data has an invalid text encoding.")
        case .cancelled: return L10n.tr("The plugin operation was cancelled.")
        case .transport: return L10n.tr("Could not connect to the service. Check the address and connection.")
        case .response: return L10n.tr("The service returned an unexpected response.")
        case .credential: return L10n.tr("Check the credential selected for this service.")
        case .interrupted: return L10n.tr("The transfer was interrupted. Try again.")
        case .malformed: return L10n.tr("The plugin received invalid data.")
        case .mismatch: return L10n.tr("The content changed or failed verification.")
        case .expired: return L10n.tr("The plugin reference is no longer valid.")
        case .bounds: return L10n.tr("The requested range exceeds the buffer.")
        case .readOnly: return L10n.tr("This buffer is read-only.")
        case .wrongType: return L10n.tr("The value does not match the declared type.")
        case .crash: return L10n.tr("The plugin helper stopped unexpectedly.")
        case .unavailable: return L10n.tr("The plugin resource is unavailable. Check its settings.")
        }
    }

    init(_ error: any Error) {
        self = error as? Self ?? (error is CancellationError ? .cancelled : .io)
    }
}

/// A resource slot has meaning only within this revision and project.
struct EditorSystemAccess: Sendable {
    let manifest: EditorSystemManifest
    let grant: EditorSystemGrant
    let project: URL
    let package: URL
    let pluginID: String
    var signed: EditorSystemRelease?
    let isCurrent: @MainActor @Sendable () -> Bool
    let inUse: @MainActor @Sendable (URL) -> Bool

    var verifySource: @Sendable () async -> Bool = { true }

    /// A selected folder may be part of a different window's project. Only
    /// the owning workbench can resolve a document without an absolute path.
    @MainActor static func isOpen(_ url: URL, owner: EditorWorkbenchViewModel, project: URL) -> Bool {
        let target = url.standardizedFileURL.path.lowercased()
        return EditorUpdateCenter.shared.registeredWorkbenches.contains { workbench in
            workbench.openDocuments.contains { document in
                let location: URL
                if let path = document.absolutePath, !path.isEmpty {
                    location = URL(fileURLWithPath: path)
                } else if workbench === owner, !document.relativePath.isEmpty {
                    location = project.appendingPathComponent(document.relativePath)
                } else {
                    return false
                }
                let file = location.standardizedFileURL.path.lowercased()
                return file == target || file.hasPrefix(target + "/")
            }
        }
    }

    func check() async throws {
        try Task.checkCancellation()
        guard await isCurrent(), grant.valid(for: manifest, project: project, revision: grant.revision, programs: false) else {
            throw EditorSystemError.changed
        }
        if let signed {
            guard (try? await signed.store.isActive(signed.item)) == true else { throw EditorSystemError.changed }
        } else {
            guard await verifySource() else { throw EditorSystemError.changed }
        }
        try Task.checkCancellation()
        guard await isCurrent() else { throw EditorSystemError.changed }
    }
}

/// Suspending delivery bounds producers to one outstanding event per job.
struct EditorSystemJob: Sendable {
    typealias Value = AdaScriptSystemValue
    typealias Event = AdaScriptSystemEvent
    let access: EditorSystemAccess
    let request: AdaScriptSystemRequest
    let id: UUID
    let deliver: @MainActor @Sendable (Event) throws -> Void
    /// URLSession supplies metadata on its serial delegate queue before the
    /// first bytes. Stream events and terminal errors share the same response.
    final class Response: Sendable {
        private let storage = Mutex<Event.HTTPResponse?>(nil)
        func record(_ response: Event.HTTPResponse) { storage.withLock { $0 = response } }
        var snapshot: Event.HTTPResponse? { storage.withLock { $0 } }
    }

    let response = Response()
    var operation: String { request.operation }
    var arguments: [Value] { request.arguments }

    func emit(_ status: Event.Status, _ payload: Value = .null) async throws {
        try Task.checkCancellation()
        try await deliver(Event(ticket: id, status: status, payload: payload, http: response.snapshot))
        try Task.checkCancellation()
    }
}

/// All VM interactions and retirement are serialized with the owning editor.
/// The actual OS work never runs in a VM callback.
@MainActor
final class EditorSystemSession {
    typealias Event = AdaScriptSystemEvent
    typealias Value = AdaScriptSystemValue
    let runtime: AdaScriptToolRuntime
    let access: EditorSystemAccess
    var inputs: () throws -> [String: AdaScriptSchemaField.Value] = { [:] }
    var refresh: () -> Void = {}
    var failed: (String) -> Void = { _ in }
    var speech: (([AdaScriptSystemRequest]) throws -> Void)?
    #if canImport(CStudioSystem)
    private let http = EditorSystemHTTP()
    private let processes = EditorSystemProcess()
    private let sockets = EditorSystemSockets()
    #if (os(Windows) || os(Linux)) && arch(x86_64)
    private let native = EditorSystemNative()
    #endif
    #endif
    /// A grant can be active in several Studio windows. Invalidate those jobs
    /// on the main actor before saving a replacement grant for the same ID.
    private struct Registration {
        weak var session: EditorSystemSession?
    }

    private static var registrations: [ObjectIdentifier: Registration] = [:]
    var invalidated: () -> Void = {}

    static func invalidate(_ id: String, project: URL? = nil, store: EditorStudioExtensionStore? = nil) {
        let active = registrations.values.compactMap(\.session)
        for session in active where session.access.pluginID == id &&
            session.access.signed?.store === store &&
            (project == nil || session.access.project.standardizedFileURL.path == project?.standardizedFileURL.path) {
            session.invalidate()
        }
    }

    private func invalidate() {
        guard !retired else {
            return
        }
        retire()
        invalidated()
    }

    private var jobs: [UUID: Task<Void, Never>] = [:]
    private(set) var retired = false

    init(runtime: AdaScriptToolRuntime, access: EditorSystemAccess) {
        self.runtime = runtime
        self.access = access
        Self.registrations = Self.registrations.filter { $0.value.session != nil }
        Self.registrations[ObjectIdentifier(self)] = Registration(session: self)
    }

    func retire() {
        guard !retired else {
            return
        }
        retired = true
        Self.registrations.removeValue(forKey: ObjectIdentifier(self))
        for task in jobs.values { task.cancel() }
        jobs.removeAll()
        #if (os(Windows) || os(Linux)) && arch(x86_64)
        Task { [native] in await native.close() }
        #endif
    }

    func drain() {
        guard !retired else {
            return
        }
        let requests = runtime.takeSystemRequests()
        let commands = requests.filter { $0.operation.hasPrefix("speech.") }
        if !commands.isEmpty {
            do {
                guard let speech, access.manifest.kind == .speech else { throw EditorSystemError.denied }
                try speech(commands)
            } catch {
                retire()
                failed(L10n.tr("Dictation failed. Check the speech provider and try again."))
                return
            }
        }
        for request in requests {
            if request.operation == "system.cancel", let target = request.arguments.first?.ticket {
                jobs[target]?.cancel()
                continue
            }
            guard let id = request.ticket else { continue }
            let job = EditorSystemJob(access: access, request: request, id: id) { [weak self] event in
                guard let self, !self.retired, self.jobs[event.ticket]?.isCancelled == false else { throw CancellationError() }
                try self.receive(event)
            }
            jobs[id] = Task { [weak self] in
                guard let self, !self.retired else {
                    return
                }
                let result: Event
                do {
                    try await job.access.check()
                    let payload = try await self.execute(job)
                    try Task.checkCancellation()
                    result = Event(ticket: id, status: .completed, payload: payload, http: job.response.snapshot)
                } catch {
                    let failure = Task.isCancelled ? .cancelled : EditorSystemError(error)
                    result = Event(
                        ticket: id,
                        status: failure == .cancelled ? .cancelled : .failed,
                        code: failure.rawValue,
                        message: failure.message,
                        http: job.response.snapshot
                    )
                }
                guard self.jobs.removeValue(forKey: id) != nil, !self.retired else {
                    return
                }
                if result.code == EditorSystemError.changed.rawValue {
                    self.retire()
                    self.failed(L10n.tr("Plugin access changed. Review access again."))
                    return
                }
                try? self.receive(result)
            }
        }
    }

    private func receive(_ event: Event) throws {
        guard !retired, access.isCurrent() else {
            invalidate()
            throw CancellationError()
        }
        do {
            try runtime.deliverSystemEvent(event, inputs: inputs())
            refresh()
            drain()
        } catch {
            retire()
            failed(error.localizedDescription)
            throw error
        }
    }

    private func execute(_ job: EditorSystemJob) async throws -> Value {
        #if canImport(CStudioSystem)
        switch job.operation.split(separator: ".").first {
        case "files": return try await EditorSystemFiles.execute(job)
        case "network": return try await http.execute(job)
        case "process": return try await processes.execute(job)
        case "sockets": return try await sockets.execute(job)
        #if (os(Windows) || os(Linux)) && arch(x86_64)
        case "native": return try await native.execute(job)
        #endif
        default: break
        }
        #endif
        throw EditorSystemError.unsupported
    }
}
