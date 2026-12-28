#if os(macOS) || os(Windows)
import AdaEngine
import Foundation

/// Owns the child handle. No command addresses a player by its executable name or by PID.
@MainActor
final class WindowPlaySession {
    #if os(macOS)
        static let destination = AdaProjectRunDestination.macOS
        private typealias PlayerProcess = MacPlayProcess
    #else
        static let destination = AdaProjectRunDestination.windows
        private typealias PlayerProcess = EditorWindowsProcess
    #endif

    private weak var editor: EditorViewModel?
    private let process: PlayerProcess
    private let channel: WindowPlayChannel
    private var pending: [UUID: CheckedContinuation<Data, any Error>] = [:]
    private var deadlines: [UUID: Task<Void, Never>] = [:]
    private var watchdog: Task<Void, Never>?
    private(set) var ready = false
    var reloadWhenReady = false
    private var lastProgress = ContinuousClock.now
    var rendering: Bool { ready && !stopping && ContinuousClock.now < lastProgress.advanced(by: .seconds(2)) }
    private var stopping = false
    private var outputDrained = false
    private var failure: String?
    var pid: Int32 { process.processIdentifier }

    init(editor: EditorViewModel, project: URL) throws {
        try EditorNativeExtensions.requireApproval(in: project)
        let session = UUID()
        let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        var environment = ProcessInfo.processInfo.environment
        environment[EditorLocalization.playerLanguageEnvironmentKey] = EditorLocalization.shared.language.rawValue
        let arguments = ["--ada-window-player", session.uuidString, project.path]
        #if os(macOS)
            let steamDirectory: URL? = nil
            let process = try PlayerProcess(executable: executable, arguments: arguments, environment: environment)
        #else
            var steamDirectory: URL?
            environment[EditorSteamworksGameLaunch.appIDEnvironmentKey] = nil
            environment[EditorSteamworksGameLaunch.libraryEnvironmentKey] = nil
            environment[EditorSteamworksAddon.nativeSDKFolderEnvironmentKey] = nil
            environment[EditorSteamworksAddon.nativeAppIDEnvironmentKey] = nil
            let settings = try ProjectSystem.loadProject(at: project)
            let nativeSteamworks = try EditorNativeExtensions.isSteamworksEnabled(in: project)
            let nativeID = try EditorSteamworksGameLaunch.nativeAppID(project: settings, hasNativePackage: nativeSteamworks)
            if let nativeID {
                guard let folder = EditorSteamworksAddon.sdkFolder(in: project) else { throw EditorSteamworksAddon.Failure.missingSDK }
                steamDirectory = try EditorSteamworksGameLaunch.developerDirectory(appID: nativeID)
                environment[EditorSteamworksAddon.nativeSDKFolderEnvironmentKey] = folder.path
            }
            do {
                if nativeID == nil, let steamworks = try EditorSteamworksGameLaunch.resolve(project: settings, at: project) {
                    steamDirectory = try steamworks.developerDirectory()
                    environment[EditorSteamworksGameLaunch.appIDEnvironmentKey] = String(steamworks.appID)
                    environment[EditorSteamworksGameLaunch.libraryEnvironmentKey] = steamworks.library.path
                }
            } catch {
                let message = (error as? EditorWindowsGameExportError).map { L10n.tr($0.rawValue) } ?? error.localizedDescription
                editor.appendGameLog([L10n.tr("Steamworks is unavailable."), message])
            }
            let process: PlayerProcess
            do {
                process = try PlayerProcess(
                    executable: executable,
                    arguments: arguments,
                    directory: steamDirectory ?? executable.deletingLastPathComponent(),
                    environment: environment,
                    showsWindow: true
                )
            } catch {
                if let steamDirectory { try? FileManager.default.removeItem(at: steamDirectory) }
                throw error
            }
        #endif
        self.editor = editor
        self.process = process
        self.channel = WindowPlayChannel(session: session, output: process.input)
        channel.read(process.output) { [weak self] in self?.receive($0) } log: { [weak self] in
            guard let self, let editor = self.editor, editor.windowPlayer === self else {
                return
            }
            editor.appendGameLog([$0])
        } closed: { [weak self] error in
            self?.outputDrained = true
            if let error { self?.fail(error) }
        }
        process.error.readabilityHandler = { [weak self] file in
            let bytes = file.availableData
            if bytes.isEmpty {
                file.readabilityHandler = nil
            } else {
                let lines = (String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .isoLatin1) ?? bytes.description).split(separator: "\n").map(String.init)
                Task { @MainActor in
                    guard let self, let editor = self.editor, editor.windowPlayer === self else {
                        return
                    }
                    editor.appendGameLog(lines)
                }
            }
        }
        let nativeExtensionSnapshot = EditorNativeExtensions.snapshotDirectory(for: session)
        Task { [weak self, exit = process.exit, steamDirectory, nativeExtensionSnapshot] in
            defer {
                if let steamDirectory { try? FileManager.default.removeItem(at: steamDirectory) }
                try? FileManager.default.removeItem(at: nativeExtensionSnapshot)
            }
            for await code in exit {
                // A failed startup can exit before the main queue processes its
                // final error. The pipe reader posts EOF after all prior messages.
                for _ in 0..<50 where self?.outputDrained == false {
                    try? await Task.sleep(for: .milliseconds(10))
                }
                if let self {
                    self.finished(code)
                } else {
                    #if os(macOS)
                        // A closed workspace may release its session before child exit.
                        Self.updateEditorPacing()
                    #endif
                }
            }
        }
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled, let self, !ready, !stopping else {
                return
            }
            fail("Player startup timed out.")
        }
    }

    deinit {
        for request in pending.values { request.resume(throwing: CancellationError()) }
        if process.isRunning { process.terminate() }
    }

    func stop() {
        guard !stopping else {
            return
        }
        stopping = true
        ready = false
        watchdog?.cancel()
        cancelRequests()
        send(.init(kind: .stop))
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, process.isRunning else {
                return
            }
            process.terminate()
        }
    }

    func request(_ kind: WindowPlayMessage.Kind, body: Data) async throws -> Data {
        guard ready, !stopping else { throw EditorAdaScriptRuntimeError.runtimeNotReady }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                pending[id] = continuation
                deadlines[id] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(kind == .scenario ? 100 : 30))
                    guard !Task.isCancelled else {
                        return
                    }
                    self?.reject(id, reason: "Timed out waiting for the game.")
                }
                send(.init(kind: kind, id: id, body: body))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.reject(id, reason: "Play request cancelled.") }
        }
    }

    private func send(_ message: WindowPlayMessage) {
        channel.send(message) { [weak self] error in
            Task { @MainActor in
                if let id = message.id { self?.reject(id, reason: error) } else { self?.fail(error) }
            }
        }
    }

    #if os(macOS)
        private static let playing = NSHashTable<WindowPlaySession>.weakObjects()

        private static func updateEditorPacing() {
            guard let worlds = AppWorldsSession.current else {
                return
            }
            Task {
                try? await worlds.withWorldAccess {
                    guard var pacing = worlds.getResource(ApplicationFramePacing.self) else {
                        return
                    }
                    pacing.idleMaximumFramesPerSecond = playing.allObjects.isEmpty ? nil : 30
                    worlds.insertResource(pacing)
                }
            }
        }

        func profile(_ command: WindowProfileCommand) {
            guard ready, !stopping, let body = try? JSONEncoder().encode(command) else {
                return
            }
            send(.init(kind: .profileCommand, body: body))
        }
    #endif

    private func receive(_ message: WindowPlayMessage) {
        guard !stopping, let editor, editor.windowPlayer === self else {
            return
        }
        switch message.kind {
        case .ready:
            lastProgress = ContinuousClock.now
            guard !ready else {
                return
            }
            watchdog?.cancel()
            ready = true
            #if os(macOS)
                Self.playing.add(self)
                Self.updateEditorPacing()
            #endif
            editor.appendOutput("Game ready (PID \(pid)).")
            if reloadWhenReady {
                reloadWhenReady = false
                editor.scheduleAdaScriptHotReload()
            }
        #if os(macOS)
        case .profileUpdate:
            if let body = message.body {
                do {
                    try editor.performance.receivePlayerProfile(body, from: self)
                } catch { editor.performance.errorMessage = error.localizedDescription }
            } else {
                editor.performance.errorMessage = message.detail
            }
        case .openPerformance:
            if let id = message.detail { editor.presentGamePerformance(id) }
        #endif
        case .logs:
            if let data = message.body, let lines = try? JSONDecoder().decode([String].self, from: data) {
                editor.appendGameLog(lines)
            }
        case .selection:
            do {
                let selection = try JSONDecoder().decode(EditorPlayInspectionModel.Snapshot?.self, from: message.body ?? Data())
                let previous = editor.inspectorSidebar.runtimeSelection
                editor.inspectorSidebar.runtimeSelection = selection
                if selection != nil, selection?.id != previous?.id { editor.presentSceneInspector() }
            } catch { editor.appendOutput("Player inspection failed: \(error.localizedDescription)") }
        case .failure:
            let reason = message.detail ?? "Player request failed."
            if let id = message.id { reject(id, reason: reason) } else { fail(reason) }
        case .result:
            guard let id = message.id else {
                return
            }
            deadlines.removeValue(forKey: id)?.cancel()
            pending.removeValue(forKey: id)?.resume(returning: message.body ?? Data())
        default:
            break
        }
    }

    private func reject(_ id: UUID, reason: String) {
        deadlines.removeValue(forKey: id)?.cancel()
        pending.removeValue(forKey: id)?.resume(throwing: WindowPlayError(message: reason))
    }

    private func cancelRequests() {
        for id in Array(pending.keys) { reject(id, reason: "Game stopped.") }
    }

    private func fail(_ reason: String) {
        guard !stopping else {
            return
        }
        failure = reason
        stop()
    }

    private func finished(_ code: Int32) {
        watchdog?.cancel()
        cancelRequests()
        process.error.readabilityHandler = nil
        #if os(macOS)
            Self.playing.remove(self)
            Self.updateEditorPacing()
            editor?.performance.playerStopped(self)
        #endif
        guard let editor, editor.windowPlayer === self else {
            return
        }
        editor.windowPlayer = nil
        editor.adaScriptHotReloadTask?.cancel()
        editor.inspectorSidebar.runtimeSelection = nil
        editor.inspectorSidebar.isInspectingPlayMode = false
        if let message = failure ?? (!stopping && (code != 0 || !ready) ? "Game process exited with code \(code)." : nil) {
            editor.workspaceStatus = .failed(message)
            editor.appendOutput(message)
        } else {
            editor.workspaceStatus = .ready
            editor.appendOutput("Game stopped (PID \(pid)).")
        }
        editor.footer.setWorkspaceFooterTitle(editor.workspaceStatus.title)
    }
}
#endif
