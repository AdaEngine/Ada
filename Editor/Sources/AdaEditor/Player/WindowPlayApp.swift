#if os(macOS) || os(Windows)
@_spi(AdaEngine) import AdaEngine
import Foundation
import MCP

/// A game-only entry point. The editor owns build selection, UI and process lifetime.
@MainActor
struct WindowPlayApp: App {
    private let runtime: EditorAdaScriptProjectRuntimeView
    private let player: WindowPlayHost
    private let title: String
    private let resizable: Bool

    static func failureMessage(_ error: any Error) -> String {
        if let extensionError = error as? EditorNativeExtensions.Failure {
            return L10n.text(extensionError.message)
        }
        if let steamworks = error as? EditorWindowsGameExportError {
            return L10n.tr(steamworks.rawValue)
        }
        return (error as? ProjectSystemError)?.message ?? error.localizedDescription
    }

    static func run(arguments: [String]) async throws {
        guard arguments.count == 4, let id = UUID(uuidString: arguments[2]) else {
            throw WindowPlayError(message: "Invalid Window Play session.")
        }
        let url = URL(fileURLWithPath: arguments[3], isDirectory: true)
        RuntimeLogStore.shared.setEnabled(true)
        EditorComponentRegistry.registerBuiltIns()
        let settings = try ProjectSystem.loadProject(at: url, fileManager: .default)
        #if os(Windows)
        let steamLaunch = EditorSteamworksGameLaunch.fromEnvironment(ProcessInfo.processInfo.environment)
        let steamSDK = ProcessInfo.processInfo.environment[EditorSteamworksAddon.nativeSDKFolderEnvironmentKey]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        let reservedLibraries = steamLaunch == nil ? [] : [EditorSteamworksGameLaunch.libraryName]
        #else
        let steamSDK: URL? = nil
        let reservedLibraries: [String] = []
        #endif
        let launch = try EditorNativeExtensions.Launch(
            payload: EditorNativeExtensions.payload(in: url, needsApproval: true, steamSDK: steamSDK),
            project: url,
            runtimeDirectory: Bundle.main.executableURL?.deletingLastPathComponent() ?? url,
            snapshot: EditorNativeExtensions.snapshotDirectory(for: id),
            reservedLibraries: reservedLibraries
        )
        defer { launch.removeSnapshot() }
        let artifact = try await Self.prepareProject(settings, at: url, nativeExtensions: launch.declarations)
        #if os(Windows)
            if let appID = try EditorSteamworksGameLaunch.nativeAppID(
                project: settings, hasNativePackage: launch.declarations.apis[EditorSteamworksAddon.nativeID] != nil
            ) {
                guard steamLaunch == nil else { throw EditorWindowsGameExportError.mixedSteamworks }
                try EditorSteamworksGameLaunch.configureNativeContext(appID: appID)
            }
            let steamworks = steamLaunch?.start()
            defer { steamworks?.shutdown() }
        #endif
        let nativeExtensions = try launch.start()
        defer { nativeExtensions?.shutdown() }
        let player = WindowPlayHost(id: id, project: url, settings: settings, window: artifact.window, nativeExtensions: launch.declarations)
        let app = try Self(player: player, artifact: artifact, nativeExtensions: nativeExtensions)
        unsafe RenderEngine.presentationMode = .synchronizedLatest
        try await AppRuntime.run(app)
    }

    static func prepareProject(
        _ settings: AdaProject, at url: URL, nativeExtensions: EditorNativeExtensions.Declarations? = nil
    ) async throws -> EditorAdaScriptProjectBuildArtifact {
        try ProjectSystem.validateRunCompatibility(of: settings, at: url, destination: WindowPlaySession.destination)
        var artifact = try EditorAdaScriptProjectBuilder().prepare(project: settings, at: url, nativeExtensions: nativeExtensions)
        if let model = artifact.sceneModel, model.requiresCSGPreparation {
            artifact.csgProducts = try await EditorCSGScene.prepare(
                model, sourceURL: artifact.sceneSourceURL, resourceRootURL: artifact.assetsDirectory
            )
        }
        return artifact
    }

    private init(
        player: WindowPlayHost, artifact: EditorAdaScriptProjectBuildArtifact, nativeExtensions: AdaScriptNativeExtensionSession?
    ) throws {
        self.player = player
        runtime = try EditorAdaScriptProjectRuntimeView(
            artifact: artifact,
            controls: player.controls,
            diagnosticsOverlay: player.settings.run.diagnosticsOverlay,
            openPerformance: player.openPerformance,
            nativeExtensions: nativeExtensions
        )
        title = artifact.window.title.flatMap { $0.isEmpty ? nil : $0 }
            ?? player.settings.project.displayName ?? player.settings.project.name ?? player.project.lastPathComponent
        resizable = artifact.window.isResizable
    }

    var body: some AppScene {
        WindowGroup {
            runtime.onAppear { player.attach() }
        }
        #if os(macOS)
            .transformAppWorlds { worlds in
                WindowPlayPerformance.install(in: worlds)
                worlds.insertResource(ApplicationFramePacing(
                    maximumFramesPerSecond: 120,
                    synchronizesWithDisplayRefreshRate: true,
                    minimumFramesPerSecond: 120
                ))
            }
        #endif
        .windowTitle(title)
        .windowMode(.windowed)
        .windowResizable(resizable)
        .minimumSize(
            width: min(320, player.controls.projectSize.width),
            height: min(240, player.controls.projectSize.height) + EditorGameWindowToolbar.height
        )
    }
}

#if os(Windows)
@MainActor
struct ExportedWindowsGameApp: App {
    private let runtime: EditorAdaScriptProjectRuntimeView
    private let title: String
    private let window: AdaProjectRuntimeWindow

    static func run(distribution: URL, manifest: EditorWindowsGameExport.Manifest) async throws {
        let project = EditorWindowsGameExport.gameDirectory(in: distribution)
        let settings = try ProjectSystem.loadProject(at: project)
        EditorComponentRegistry.registerBuiltIns()
        let extensionLaunch = try EditorNativeExtensions.Launch(
            payload: EditorNativeExtensions.payload(in: project, needsApproval: false),
            project: project,
            runtimeDirectory: distribution
        )
        defer { extensionLaunch.removeSnapshot() }
        let artifact = try await WindowPlayApp.prepareProject(settings, at: project, nativeExtensions: extensionLaunch.declarations)
        if let appID = try EditorSteamworksGameLaunch.nativeAppID(
            project: settings, hasNativePackage: extensionLaunch.declarations.apis[EditorSteamworksAddon.nativeID] != nil
        ) {
            guard manifest.steamAppID == nil else { throw EditorWindowsGameExportError.mixedSteamworks }
            try EditorSteamworksGameLaunch.configureNativeContext(appID: appID)
        }
        let launch = manifest.steamAppID.map { appID in
            EditorSteamworksGameLaunch(appID: appID, library: distribution.appendingPathComponent(EditorSteamworksGameLaunch.libraryName))
        }
        let steamworks = launch?.start()
        defer { steamworks?.shutdown() }
        let nativeExtensions = try extensionLaunch.start()
        defer { nativeExtensions?.shutdown() }
        unsafe RenderEngine.presentationMode = .synchronizedLatest
        let runtime = try EditorAdaScriptProjectRuntimeView(artifact: artifact, diagnosticsOverlay: false, nativeExtensions: nativeExtensions)
        let title = artifact.window.title.flatMap { $0.isEmpty ? nil : $0 }
            ?? settings.project.displayName ?? settings.project.name ?? "AdaScript Game"
        try await AppRuntime.run(Self(runtime: runtime, title: title, window: artifact.window))
    }

    var body: some AppScene {
        WindowGroup { runtime }
            .windowTitle(title)
            .windowMode(.windowed)
            .windowResizable(window.isResizable)
            .minimumSize(width: Float(window.size.width), height: Float(window.size.height))
    }
}
#endif

@MainActor
private final class WindowPlayHost {
    let controls: EditorGameWindowControls
    let project: URL
    let settings: AdaProject
    private let nativeExtensions: EditorNativeExtensions.Declarations
    private let channel: WindowPlayChannel
    private weak var window: UIWindow?
    #if os(macOS)
        private let profile = WindowPlayPerformance()
        var openPerformance: ((String) -> Void)? {
            { [weak self] id in self?.send(.init(kind: .openPerformance, detail: id)) }
        }
    #else
        var openPerformance: ((String) -> Void)? { nil }
    #endif
    private var runningScenario = false
    private var reloadTask: Task<Void, Never>?

    init(id: UUID, project: URL, settings: AdaProject, window: AdaProjectRuntimeWindow, nativeExtensions: EditorNativeExtensions.Declarations) {
        self.channel = WindowPlayChannel(session: id, output: WindowPlayChannel.replies)
        self.project = project
        self.settings = settings
        self.nativeExtensions = nativeExtensions
        controls = EditorGameWindowControls(projectSize: Size(width: Float(window.size.width), height: Float(window.size.height)))
    }

    func attach() {
        guard window == nil, let manager = UIWindowManager.shared,
              let window = manager.activeWindow ?? manager.windows.values.first?.value else { return }
        self.window = window
        #if os(macOS)
            // Closing the last window normally leaves a macOS application running.
            window.onDidDisappear = { Foundation.exit(0) }
        #endif
        controls.attachPlayerWindow(window) { [weak self] selection in
            guard let body = try? JSONEncoder().encode(selection) else {
                return
            }
            self?.send(.init(kind: .selection, body: body))
        }
        channel.read(.standardInput) { [weak self] message in
            guard let self else {
                return
            }
            switch message.kind {
            #if os(macOS)
            case .profileCommand:
                if let body = message.body, let command = try? JSONDecoder().decode(WindowProfileCommand.self, from: body) {
                    self.profile.handle(command)
                }
            #endif
            case .stop:
                self.window?.close()
            case .reload:
                // Wait for any VM swap before comparing the next source generation.
                let previous = self.reloadTask
                self.reloadTask = Task {
                    await previous?.value
                    await self.handle(message)
                }
            default:
                Task { await self.handle(message) }
            }
        } log: { _ in } closed: { [weak self] _ in self?.window?.close() }
        Task { [weak self] in
            // A minimized game can stop producing frames. Only live games should
            // suspend animation in the editor's idle 3D preview.
            var lastFrame = 0
            var cursor = 0
            while let self, self.window != nil {
                let frame = SceneViewFrameRegistry.latest(label: EditorGameFrameCapture.gameLabel)?.frameSequence ?? 0
                if frame > lastFrame {
                    lastFrame = frame
                    send(.init(kind: .ready))
                }
                #if os(macOS)
                    do {
                        // Studio accepts subscriptions only after the ready message.
                        if lastFrame > 0, let update = try profile.update(targetID: controls.performanceTarget) {
                            send(update)
                        }
                    } catch {
                        send(.init(kind: .profileUpdate, detail: error.localizedDescription))
                    }
                #endif
                let batch = RuntimeLogStore.shared.read(after: cursor, limit: 500)
                cursor = batch.nextCursor
                if !batch.entries.isEmpty {
                    var lines = batch.entries.map { "\($0.level.uppercased()) [\($0.label)] \($0.message)" }
                    if batch.dropped > 0 { lines.insert("Dropped \(batch.dropped) game log entries.", at: 0) }
                    if let data = try? JSONEncoder().encode(lines) { send(.init(kind: .logs, body: data)) }
                }
                try? await Task.sleep(for: .milliseconds(lastFrame == 0 ? 50 : 250))
            }
        }
    }

    private func send(_ message: WindowPlayMessage) {
        channel.send(message) { error in
            try? FileHandle.standardError.write(contentsOf: Data((error + "\n").utf8))
        }
    }

    private func handle(_ message: WindowPlayMessage) async {
        guard let id = message.id, let body = message.body else {
            return
        }
        do {
            let result: Data
            switch message.kind {
            case .reload:
                let overrides = try JSONDecoder().decode([String: String].self, from: body)
                let updated = try ProjectSystem.loadProject(at: project, fileManager: .default)
                let artifact = try EditorAdaScriptProjectBuilder().prepare(
                    project: updated,
                    at: project,
                    sourceOverrides: overrides,
                    validatesRuntime: false,
                    nativeExtensions: nativeExtensions
                )
                let changed = try await controls.reloadAdaScript(artifact)
                result = try JSONEncoder().encode(changed ? artifact.report.sourceCount : 0)
            case .capture:
                let args = try JSONDecoder().decode([String: Value].self, from: body)
                let frame = try await EditorGameFrameCapture.captureTool(
                    projectURL: project, cameraName: args["cameraName"]?.stringValue, maxDimension: args["maxDimension"]?.intValue
                )
                result = try JSONSerialization.data(withJSONObject: frame)
            case .screenshot:
                let args = try JSONDecoder().decode([String: String].self, from: body)
                guard let source = SceneViewFrameRegistry.latest(label: EditorGameFrameCapture.gameLabel) else {
                    throw EditorAdaScriptRuntimeError.runtimeNotReady
                }
                let frame = try await EditorGameFrameCapture.captureForMCP(
                    source: source, cameraEntityID: args["id"].flatMap(Int.init), cameraName: args["name"]
                )
                result = try JSONEncoder().encode(frame)
            case .scenario:
                guard !runningScenario else { throw WindowPlayError(message: "A Play scenario is already running.") }
                runningScenario = true
                defer { runningScenario = false }
                let args = try JSONDecoder().decode([String: Value].self, from: body)
                let scenario = try EditorPlayScenario.parse(args)
                guard scenario.target == .play else { throw EditorAdaScriptRuntimeError.runtimeNotReady }
                let host = try EditorSceneViewScenarioHost.attachToPlay()
                let directory = EditorGameFrameCapture.capturesDirectory(projectURL: project)
                let runner = EditorPlayScenarioRunner(host: host) { image, label in
                    try EditorGameFrameCapture.write(image, to: directory, name: "scenario-\(label)").path
                }
                let report = await runner.run(scenario)
                await host.stopAndWait()
                result = try JSONSerialization.data(withJSONObject: report)
            default:
                throw WindowPlayError(message: "Unsupported game command.")
            }
            send(.init(kind: .result, id: id, body: result))
        } catch {
            send(.init(kind: .failure, id: id, detail: WindowPlayApp.failureMessage(error)))
        }
    }
}
#endif
