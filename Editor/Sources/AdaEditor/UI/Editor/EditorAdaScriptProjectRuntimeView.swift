@_spi(AdaEngine) import AdaEngine
import AdaMultiplayer
import Foundation

enum EditorAdaScriptRuntimeError: Error, LocalizedError {
    case windowManagerUnavailable
    case runtimeNotReady

    var errorDescription: String? {
        switch self {
        case .windowManagerUnavailable:
            "AdaScript runtime cannot create a window because the window manager is unavailable."
        case .runtimeNotReady:
            "AdaScript runtime did not finish starting before the edit was applied."
        }
    }
}

@MainActor
struct EditorAdaScriptProjectRuntimeView: View {
    let performanceSession = EditorGamePerformanceSession()
    private let artifact: EditorAdaScriptProjectBuildArtifact
    private let controls: EditorGameWindowControls?
    private let showsControls: Bool
    private let onWorldReady: (@MainActor () -> Void)?
    private let previewCapture: EditorProjectPreviewCapture?
    private let entryView: AdaScriptView?
    private let scriptPlugin: AdaScriptPlugin?
    private let objectCatalog: AdaScriptObjectCatalog
    private let directories: ProjectDirectories
    private let diagnosticsSession: GameDiagnosticsSession?
    private let openPerformance: ((String) -> Void)?
    #if os(iOS)
    private var playback: SceneViewPerspectivePlayback?

    func fullScreenPlayback(for idiom: UserInterfaceIdiom) -> Self {
        var game = self
        game.playback = MobileEditorFramePacingPlugin.playback(
            for: idiom,
            uses3D: artifact.plugins.contains(.core3D),
            rendering: artifact.plugins.rendering
        )
        return game
    }
    #endif

    var diagnostics: [String] { (scriptPlugin?.diagnostics ?? []) + objectCatalog.diagnostics }

    init(
        artifact: EditorAdaScriptProjectBuildArtifact,
        controls: EditorGameWindowControls? = nil,
        showsControls: Bool = true,
        previewCapture: EditorProjectPreviewCapture? = nil,
        diagnosticsOverlay: Bool = false,
        openPerformance: ((String) -> Void)? = nil,
        onWorldReady: (@MainActor () -> Void)? = nil,
        nativeExtensions: AdaScriptNativeExtensionSession? = nil
    ) throws {
        guard artifact.nativeExtensions.isEmpty || nativeExtensions != nil else { throw EditorNativeExtensions.Failure.needsWindowPlay }
        self.artifact = artifact
        self.controls = controls
        self.showsControls = showsControls
        self.previewCapture = previewCapture
        self.openPerformance = openPerformance
        self.onWorldReady = onWorldReady
        #if os(Windows) || os(macOS) || os(Linux)
            diagnosticsSession = diagnosticsOverlay && controls == nil ? GameDiagnosticsSession() : nil
            if diagnosticsOverlay { controls?.setStatsPresented(true) }
        #else
            diagnosticsSession = diagnosticsOverlay ? GameDiagnosticsSession() : nil
        #endif
        directories = try artifact.assetDirectories()
        EditorComponentRegistry.registerBuiltIns()
        // Scriptable UI resolves resource types before the world's plugins start.
        if artifact.plugins.contains(.multiplayer) {
            AdaScriptMultiplayerState.registerRuntimeType()
        }
        self.entryView = try artifact.entry.view.map { identifier in
            try AdaScriptView(
                sources: artifact.sources,
                identifier: identifier
            )
        }
        self.objectCatalog = try artifact.scenePlayRuntime.makeScriptableCatalog(nativeExtensions: nativeExtensions)
        self.scriptPlugin = try artifact.scenePlayRuntime.makeScriptPlugin(nativeExtensions: nativeExtensions)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsControls, let controls {
                #if os(Windows) || os(macOS) || os(Linux)
                    EditorPlaytestToolbar(controls: controls)
                        .environment(\.theme, .adaEditor)
                        .zIndex(1)
                #elseif !os(iOS) && !os(Android)
                    EditorGameWindowToolbar(controls: controls)
                #endif
            }
            GeometryReader { geometry in
                gameContent(size: geometry.size)
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .background(.black)
        .onDisappear {
            performanceSession.stop()
            controls?.finish()
        }
    }

    private func gameContent(size: Size) -> some View {
        ZStack {
            SceneView(
                isInteractive: controls?.inputEnabled ?? true,
                useSceneCameras: usesSceneCameras,
                make: { app in configureRuntime(&app) },
                updateContent: { _, _ in
                    controls?.refresh()
                    onWorldReady?()
                },
                onFrameRendered: { _ in previewCapture?.framePublished() }
            )
            .frameCaptureLabel(previewCapture?.label ?? EditorGameFrameCapture.gameLabel)
            #if os(Windows) || os(macOS) || os(Linux)
                .onPrepareRenderedFrame { world, texture in
                    guard let controls else {
                        return {}
                    }
                    return controls.prepareFrame(world: world, texture: texture)
                }
            #endif
            #if os(Windows)
                .maximumPendingFrames(2)
            #endif
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)

            if let entryView {
                entryView
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .allowsHitTesting(controls?.inputEnabled ?? true)
            }
            if let diagnosticsSession {
                GameDiagnosticsOverlay(session: diagnosticsSession, frameTimeLabel: L10n.text("Frame time"), millisecondsUnit: L10n.text("ms"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .allowsHitTesting(false)
            }
            #if os(Windows) || os(macOS) || os(Linux)
                if let controls { EditorPlaytestOverlay(controls: controls, size: size).environment(\.theme, .adaEditor) }
            #endif
        }
        .frame(width: size.width, height: size.height)
    }

    var usesSceneCameras: Bool { artifact.plugins.contains(.core3D) || hasSceneCamera }

    private var hasSceneCamera: Bool {
        artifact.sceneModel?.entities.contains { entity in
            entity.components[EditorBuiltInComponentType.camera] != nil
        } == true
    }

    /// Installs the game's plugins and scene. Shared by the Play window and offscreen automation runs.
    func configureRuntime(
        _ app: inout AppWorlds,
        includesEntryScene: Bool = true,
        isImmersive: Bool = false,
        onInitialScenePrepared: (@MainActor @Sendable (World, EditorSceneRuntimeLoadResult) -> Void)? = nil
    ) {
        #if os(iOS)
        if let playback, !isImmersive { app.insertResource(playback) }
        #endif
        diagnosticsSession?.attach(to: app)
        performanceSession.attach(app, title: artifact.report.entryDescription)
        app.addPlugin(TransformPlugin())
        app.addPlugin(InputPlugin(actions: artifact.scenePlayRuntime.inputActions))
        app.addPlugin(RenderWorldPlugin())
        app.addPlugin(EventsPlugin())
        app.addPlugin(CameraPlugin())
        app.addPlugin(AssetsPlugin(directories: directories))
        app.addPlugin(VisibilityPlugin())
        app.addPlugin(TextPlugin())
        app.addPlugin(ScenePlugin(includesModel3D: artifact.plugins.contains(.model3D)))
        app.addPlugin(Camera2DControllerPlugin())
        app.addPlugin(EditorProjectScriptObjectsPlugin(catalog: objectCatalog))
        installFeaturePlugins(in: &app)
        // Draws scene overlays into the game frame, so Play and captured frames match.
        if !isImmersive {
            app.addPlugin(ViewportUIOverlayPlugin())
            app.addPlugin(ScenePanelPlugin())
        }
        if let scriptPlugin {
            app.addPlugin(scriptPlugin)
        }
        if includesEntryScene, let sceneModel = artifact.sceneModel {
            app.addPlugin(EditorAdaScriptRuntimeEntryPlugin(
                sceneModel: sceneModel,
                assetsDirectory: artifact.assetsDirectory,
                sourceURL: artifact.sceneSourceURL,
                recordsAchievement: !isImmersive,
                csgProducts: artifact.csgProducts,
                onInitialScenePrepared: onInitialScenePrepared
            ))
        }
        controls?.attach(world: app.main)
        controls?.attach(
            app: app,
            scriptPlugin: scriptPlugin,
            sources: artifact.sources,
            scriptableSchemas: artifact.scenePlayRuntime.schemas,
            scriptableCatalog: objectCatalog
        )
        controls?.attachPlaytest(to: app)
        #if os(Windows) || os(macOS) || os(Linux)
            controls?.setPerformanceAction(target: performanceSession.targetID, open: openPerformance)
        #endif
    }

    private func installFeaturePlugins(in app: inout AppWorlds) {
        for pluginID in artifact.plugins.pluginIDs {
            if installRenderingPlugin(pluginID, in: &app) {
                continue
            }
            if installSimulationPlugin(pluginID, in: &app) {
                continue
            }
            installServicePlugin(pluginID, in: &app)
        }
    }

    private func installRenderingPlugin(
        _ pluginID: AdaProjectRuntimePluginID,
        in app: inout AppWorlds
    ) -> Bool {
        switch pluginID {
        case .core2D:
            app.addPlugin(Core2DPlugin())
        case .core3D:
            app.addPlugin(Core3DPlugin())
        case .light2D:
            app.addPlugin(Light2DPlugin())
        case .mesh2D:
            app.addPlugin(Mesh2DPlugin())
        case .model3D:
            break
        case .sprite:
            app.addPlugin(SpritePlugin())
        case .upscale:
            app.addPlugin(UpscalePlugin())
        default:
            return false
        }
        return true
    }

    private func installSimulationPlugin(
        _ pluginID: AdaProjectRuntimePluginID,
        in app: inout AppWorlds
    ) -> Bool {
        switch pluginID {
        case .navigation3D:
            app.addPlugin(Navigation3DPlugin())
        case .physics2D:
            let gravity = artifact.plugins.physics2DGravity
            app.addPlugin(Physics2DPlugin(gravity: [Float(gravity[0]), Float(gravity[1])]))
        case .physics3D:
            app.addPlugin(artifact.plugins.physics3DPlugin())
        default:
            return false
        }
        return true
    }

    private func installServicePlugin(
        _ pluginID: AdaProjectRuntimePluginID,
        in app: inout AppWorlds
    ) {
        switch pluginID {
        case .audio:
            #if os(Windows) || os(macOS) || os(Linux) || os(iOS)
                app.addPlugin(artifact.plugins.audioPlugin(isolatedOutput: controls != nil))
            #else
                app.addPlugin(artifact.plugins.audioPlugin())
            #endif
        case .multiplayer:
            app.addPlugin(EditorAdaScriptMultiplayerPlugin(settings: artifact.plugins.multiplayer))
        case .tilemap:
            app.addPlugin(TileMapPlugin())
        default:
            assertionFailure("Unsupported runtime plugin: \(pluginID.rawValue)")
        }
    }
}

struct EditorAdaScriptRuntimeEntryPlugin: Plugin {
    let sceneModel: EditorSceneModel
    let assetsDirectory: URL
    var sourceURL: URL?
    var recordsAchievement = true
    var trackedScenePlay: EditorTrackedScenePlay?
    var onInitialSceneLoaded: (@MainActor @Sendable (EditorSceneRuntimeLoadResult) -> Void)?
    var csgProducts: [EditorCSGScene.Product] = []
    var onInitialScenePrepared: (@MainActor @Sendable (World, EditorSceneRuntimeLoadResult) -> Void)?

    func setup(in app: borrowing AppWorlds) {
        guard let navigator = app.main.getResource(SceneNavigator.self) else {
            assertionFailure("ScenePlugin must install SceneNavigator before the runtime entry")
            return
        }
        navigator.setSceneLoader { path, reportProgress in
            let url = try Self.sceneURL(for: path, in: assetsDirectory)
            let prepared = try await EditorRuntimeScenePreparation.prepare(at: url, assetsDirectory: assetsDirectory, reportProgress: reportProgress)
            // Give the outgoing UI a frame to display the installation stage.
            try await Task.sleep(for: .milliseconds(32))
            return try await MainActor.run {
                try withExtendedLifetime(prepared) {
                    let scene = Scene(name: prepared.model.scene.name)
                    var result = EditorSceneFileLoader.load(
                        model: prepared.model.withoutCSGAuthoring(), into: scene.world, sourceURL: url, resourceRootURL: assetsDirectory
                    )
                    EditorCSGScene.install(prepared.csgProducts, in: scene.world, result: &result)
                    guard result.warnings.isEmpty else {
                        throw EditorRuntimeSceneNavigationError.invalidScene(result.warnings.joined(separator: "\n"))
                    }
                    return scene
                }
            }
        }
        let scene = Scene(name: sceneModel.scene.name)
        let runtimeModel = sceneModel.withoutCSGAuthoring()
        var result = EditorSceneFileLoader.load(model: runtimeModel, into: scene.world, sourceURL: sourceURL, resourceRootURL: assetsDirectory)
        EditorCSGScene.install(csgProducts, in: scene.world, result: &result)
        trackedScenePlay?.install(in: scene.world, result: result)
        onInitialScenePrepared?(scene.world, result)
        navigator.installInitialScene(scene, make: {
            let scene = Scene(name: sceneModel.scene.name)
            var result = EditorSceneFileLoader.load(model: runtimeModel, into: scene.world, sourceURL: sourceURL, resourceRootURL: assetsDirectory)
            EditorCSGScene.install(csgProducts, in: scene.world, result: &result)
            onInitialScenePrepared?(scene.world, result)
            return scene
        })
        onInitialSceneLoaded?(result)
        if recordsAchievement, result.warnings.isEmpty {
            EditorAchievementBootstrap.center?.record(EditorAchievementRules.playedScene(sceneModel, adaScript: true))
        }
    }

    private static func sceneURL(for path: String, in root: URL) throws -> URL {
        guard path.hasPrefix("@res://"), path.hasSuffix(".ascn") else {
            throw EditorRuntimeSceneNavigationError.invalidPath(path)
        }
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        let url = root.appendingPathComponent(String(path.dropFirst("@res://".count)))
            .resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(root.path + "/") else {
            throw EditorRuntimeSceneNavigationError.invalidPath(path)
        }
        return url
    }
}

private enum EditorRuntimeSceneNavigationError: Error, LocalizedError {
    case invalidPath(String)
    case invalidScene(String)

    var errorDescription: String? {
        switch self {
        case let .invalidPath(path): "Invalid project scene path: \(path)"
        case let .invalidScene(detail): "Cannot load scene: \(detail)"
        }
    }
}
