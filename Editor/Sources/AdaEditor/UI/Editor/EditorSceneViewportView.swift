@_spi(AdaEngine) import AdaEngine
import AdaSpine
@_spi(Internal) import AdaUI
import Foundation
#if canImport(StudioProjectPreview)
import StudioProjectPreview
#endif

enum EditorSceneViewportDisplayMode: String {
    case twoD = "2D"
    case threeD = "3D"
}

enum EditorSceneViewportRenderingMode: String, CaseIterable {
    case shaded = "Shaded"
    case wireframe = "Wireframe"
    case shadedWireframe = "Shaded + Wireframe"

    var debugView: DebugView3D {
        switch self {
        case .shaded: .none
        case .wireframe: .wireframe
        case .shadedWireframe: .shadedWireframe
        }
    }
}

enum EditorSceneViewportTool: String, CaseIterable {
    case select = "Select"
    case translate = "Move"
    case scale = "Scale"
    case rotate = "Rotate"

    var shortcut: KeyCode {
        switch self {
        case .select: .num1
        case .translate: .num2
        case .scale: .num3
        case .rotate: .num4
        }
    }
}

struct EditorSceneViewportView: View {
    let document: EditorSceneDocument
    let resourceRootURL: URL?
    var uiCatalog: UICatalog = .standard
    let inspectorViewModel: EditorInspectorSidebarViewModel
    let playModeState: EditorPlayModeState
    var trackedScenePlay: EditorTrackedScenePlay?
    let playRuntime: EditorScenePlayRuntime?
    let onEntitySelected: (() -> Void)?
    let onPlay: (() -> Void)?
    let onStop: (() -> Void)?
    let onDocumentChanged: (EditorSceneDocument) -> Void
    var onSceneInspectorRequested: (() -> Void)?
    var initialDisplayMode: EditorSceneViewportDisplayMode = .twoD
    var isAssetPreview = false
    var onEditWorldReady: ((World) -> Void)?
    var annotationAgent: EditorAgentViewModel?
    var onAnnotationAdded: (() -> Void)?
    var onPreviewLoading: ((Bool, UUID) -> Void)?
    var isDocumentActive = true
    var sessionViewer: EditorSessionViewerModel?
    var mobileWorkspace: MobileEditorWorkspaceSession?
    @State private var showMobileOptions = false

    @State private var sequencePlayer = EditorSceneSequencePlayer()
    @State private var performanceSession = EditorGamePerformanceSession()
    @State private var playtest = EditorGameWindowControls(projectSize: .zero)
    @State var viewportPresentation = EditorViewportPresentation()
    @State var projectWarning: String?
    @State var runtimeWarnings: [String] = []
    @State private var playMeshCollisionIssue: String?
    private let meshCollisionOwners = EntityQuery(where: .has(SceneMeshCollisionStatus.self))
    @State private var isLoadingScene = false
    @State private var hasInstancedCSG = false
    @State private var loadingProgress = EditorSceneProgressState()
    @State private var showsBones = false
    @State private var showsEntityMarkers = false
    @State private var displayMode: EditorSceneViewportDisplayMode = .twoD
    @State private var activeTool: EditorSceneViewportTool = .translate
    @State private var documentViewport = EditorSceneViewportModel()
    var viewportModel: EditorSceneViewportModel { mobileWorkspace?.viewport ?? documentViewport }
    @State private var displayedSessionCameras: [UUID: EditorSessionCamera] = [:]
    @State private var displayedSessionScene: String?
    @Environment(\.theme) var theme
    @Environment(\.viewProxy) var viewProxy
    @Environment(\.workbenchInspection) private var workbenchInspection
    @Environment(\.sceneAuthor) private var author
    @Environment(\.cinematicPreview) private var cinematicPreview
    @Environment(\.playPerformancePresenter) private var playPerformancePresenter

    private var activeCinematicPreview: EditorCinematicViewModel.Preview? {
        guard isDocumentActive, !isPlayingThisDocument, cinematicPreview?.preview?.documentID == document.id else {
            return nil
        }
        return cinematicPreview?.preview
    }

    var body: some View {
        // A declaration is required inside AdaUI's result builder.
        // swiftlint:disable:next redundant_discardable_let
        let _ = configureReadyViewport()
        ZStack {
            theme.editorColors.surfaceElevated

            if let errorMessage = document.errorMessage {
                viewportMessage(title: "Unable to open scene", message: errorMessage)
            } else if isPlayingThisDocument {
                playViewport
                    .onDisappear {
                        performanceSession.stop()
                        playtest.finish()
                        sequencePlayer.stop()
                        playMeshCollisionIssue = nil
                    }
            } else {
                editViewport
            }
        }
        .accessibilityIdentifier("AdaEditor.SceneViewport.\(document.title)")
        .onAppear {
            viewportModel.resumePresentation()
            if let mobileWorkspace, mobileWorkspace.presentedDocumentID == document.id {
                selectViewportMode(viewportModel.displayMode)
                activeTool = viewportModel.activeTool
            } else {
                mobileWorkspace?.presentedDocumentID = document.id
                selectViewportMode(has3DGeometry ? .threeD : initialDisplayMode)
                if mobileWorkspace != nil { activeTool = viewportModel.activeTool }
            }
            if isAssetPreview || sessionViewer != nil { selectTool(.select) }
        }
        .onChange(of: has3DGeometry) { _, hasModels in
            if hasModels { selectViewportMode(.threeD) }
        }
        .onChange(of: activeCinematicPreview) { _, preview in
            viewportModel.endNavigationGesture()
            do { try viewportModel.updateCinematicPreview(preview, assets: resourceRootURL) } catch {
                cinematicPreview?.message = L10n.tr(error.localizedDescription)
            }
        }
        .onChange(of: inspectorViewModel.shaderPreviewRevision) { _, _ in
            viewportModel.shaderPreview = inspectorViewModel.shaderPreview
            if !isPlayingThisDocument {
                _ = viewportModel.reloadSceneRuntimeIfReady()
                if isDocumentActive, let model = viewportModel.sceneModel, let selected = viewportModel.selectedEditorID,
                   let entity = model.entities.first(where: { $0.id == selected }),
                   entity.components.values.contains(where: { EditorShaderFields.reference($0) != nil }) {
                    inspectorViewModel.selectEntity(viewportModel.selectedEntityViewModel(editorID: selected, model: model))
                }
            }
        }
        .onChange(of: sessionViewer?.assetRevision) { _, revision in
            if revision != nil { _ = viewportModel.reloadSceneRuntimeIfReady(refreshesResources: true) }
        }
        .onDisappear {
            viewportModel.disconnectAfterFrame()
            inspectorViewModel.clearSceneViewportActions(owner: viewportModel)
        }
        .onChange(of: isPlayingThisDocument) { _, playing in
            viewportModel.endNavigationGesture()
            if playing && viewportModel.terrainEditing.isEnabled { viewportModel.setTerrainEditing(false) }
        }
        .onChange(of: isDocumentActive) { _, active in
            if !active {
                if viewportModel.terrainEditing.isEnabled { viewportModel.setTerrainEditing(false) }
                viewportModel.decalEditing.cancel()
                viewportModel.meshEditing.cancelGesture()
                inspectorViewModel.clearSceneViewportActions(owner: viewportModel)
            }
        }
    }

    private var isPlayingThisDocument: Bool {
        if case let .playing(sceneDocumentID, _) = playModeState {
            return sceneDocumentID == document.id
        }

        return false
    }

    private func configureReadyViewport() {
        viewportModel.shaderPreview = inspectorViewModel.shaderPreview
        viewportModel.setPresentationActive(isDocumentActive)
        guard isDocumentActive else {
            return
        }
        guard !document.isLoading, document.errorMessage == nil else {
            return
        }
        workbenchInspection?.viewport = viewportModel
        if isPlayingThisDocument {
            preparePlayModeViewport()
        } else {
            configureViewportModel()
        }
    }

    private var has3DGeometry: Bool {
        if hasInstancedCSG {
            return true
        }
        return document.sceneModel?.entities.contains {
            $0.components[EditorBuiltInComponentType.model3DSource] != nil
                || $0.components[EditorBuiltInComponentType.mesh3D] != nil
                || $0.components[EditorTerrainPayload.typeName] != nil
                || $0.components[EditorBuiltInComponentType.terrain3DSource] != nil
                || $0.components[EditorCSGScene.groupType] != nil
        } == true
    }

    private var editViewport: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: mobileWorkspace == nil ? viewportToolbarHeight : 0)
            // Keep the viewport, compass and controls mounted as the window
            // changes size within the same toolbar arrangement.
            GeometryReader(projecting: { $0.width >= 680 }) { fitsInline in
                ZStack(anchor: .bottomLeading) {
                    SceneView(
                        isInteractive: isDocumentActive,
                        updatesWhenWindowInactive: false,
                        make: { app in
                            viewportModel.allowsFlightAdjustment = !isAssetPreview && sessionViewer == nil
                            if isAssetPreview {
                                viewportModel.threeDPosition = Vector3(0, 0, -5)
                                viewportModel.threeDPitch = 0
                                viewportModel.perspectiveBlend = 1
                            }
                            guard configureSceneViewApp(&app) else {
                                return
                            }
                            let world = app.main
                            let presentation = viewportPresentation
                            viewportModel.loadSceneWorld(
                                world,
                                application: app,
                                waitsForLoadedSceneFrame: true,
                                onLoadingChanged: { [owner = viewportModel.previewOwner] loading in
                                    isLoadingScene = loading
                                    onPreviewLoading?(loading, owner)
                                },
                                onLoadingProgress: { loadingProgress.value = $0 },
                                onPreviewBatch: { [weak presentation] in
                                    presentation?.invalidateAnnotations()
                                    viewProxy.setNeedsDisplay()
                                },
                                onLoaded: { result in
                                    hasInstancedCSG = !result.csgTargets.isEmpty
                                    if runtimeWarnings != result.warnings { runtimeWarnings = result.warnings }
                                    redrawViewport()
                                    onEditWorldReady?(world)
                                }
                            )
                        },
                        updateContent: { world, deltaTime in
                            let bonesEnabled = showsBones && displayMode == .threeD
                            if let overlay = world.getResource(EditorSkeleton3DOverlay.self), overlay.isEnabled != bonesEnabled {
                                overlay.isEnabled = bonesEnabled
                                viewportModel.invalidatePreviewFrame()
                            }
                            var didChangeViewport = false
                            #if os(Windows)
                                var needsCameraSnapshot = false
                            #endif
                            if let input = world.getResource(Input.self) {
                                for event in input.getInputEvents() {
                                    let handled = viewportModel.handleInput(
                                        event,
                                        allowsToolShortcuts: !isAssetPreview && sessionViewer == nil,
                                        onSelectTool: selectTool
                                    )
                                    if let mouse = event as? MouseEvent {
                                        workbenchInspection?.observedInput(mouse)
                                        #if os(Windows)
                                            if handled, viewportModel.isCameraOrbiting, mouse.phase == .changed, mouse.button != .scrollWheel {
                                                needsCameraSnapshot = true
                                                continue
                                            }
                                        #endif
                                    }
                                    didChangeViewport = didChangeViewport || handled
                                }
                            }
                            if viewportModel.update(deltaTime: deltaTime) {
                                didChangeViewport = true
                            }
                            if isDocumentActive && updateSession(deltaTime: deltaTime, playing: false) {
                                didChangeViewport = true
                            }
                            #if canImport(StudioProjectPreview)
                            if displayMode == .threeD { publishPreview(world, deltaTime: Float(deltaTime)) }
                            #endif
                            if didChangeViewport {
                                redrawViewport()
                            }
                            #if os(Windows)
                                if needsCameraSnapshot && !didChangeViewport {
                                    viewportPresentation.refresh(viewportModel: viewportModel)
                                }
                            #endif
                        }
                    )
                    .activatesOnKeyboardFocus(!isAssetPreview)
                    .onPrepareFramePresentation {
                        viewportModel.preparePreviewFrame()
                        let publish = viewportPresentation.prepareFrame(viewportModel: viewportModel, theme: viewportPresentation.annotationTheme)
                        let finishLoading = viewportModel.prepareLoadedScenePresentation()
                        #if os(Windows)
                            return {
                                let generation = viewportPresentation.presentedAnnotations?.generation
                                publish()
                                finishLoading?()
                                // Redraw the companion geometry only when its scene frame is ready to display.
                                if generation != viewportPresentation.presentedAnnotations?.generation {
                                    viewProxy.setNeedsDisplay()
                                }
                            }
                        #else
                            guard let finishLoading else {
                                return publish
                            }
                            return {
                                publish()
                                finishLoading()
                            }
                        #endif
                    }
                    #if os(Windows)
                        .maximumPendingFrames(2)
                    #endif
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .accessibilityIdentifier("AdaEditor.SceneViewport.Surface")
                    .onContainedFocusChange { focused in
                        if !focused { viewportModel.endNavigationGesture() }
                    }

                    // Retained scenes stay prepared behind asset tabs. Their custom drawing
                    // layers must be removed while inactive; inherited opacity does not hide them.
                    if isDocumentActive {
                        viewportSceneOverlay(fitsInlineTools: fitsInline)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        if let sessionViewer {
                            sessionCameraLayer(sessionViewer.participants)
                        } else if let sessionHost {
                            sessionCameraLayer(sessionHost.participants)
                        }
                    }

                    if let mobileWorkspace {
                        MobileSceneControls(
                            workspace: mobileWorkspace,
                            tool: activeTool,
                            displayMode: displayMode,
                            loading: isLoadingScene,
                            select: selectTool,
                            selectDisplayMode: selectViewportMode,
                            focus: focusMobileSelection,
                            play: { onPlay?() },
                            options: { showMobileOptions.toggle() }
                        )
                    } else if !usesInlineSceneControls(fits: fitsInline) {
                        sceneControls()
                    }
                    if isLoadingScene {
                        EditorSceneLoadingIndicator(state: loadingProgress)
                    } else if mobileWorkspace == nil {
                        statusBar
                    }
                    if !isLoadingScene && viewportModel.decalEditing.isPlacing {
                        Text(L10n.tr(viewportModel.decalEditing.message ?? "Click a surface to place the decal."))
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.text)
                            .padding(8)
                            .background(theme.editorColors.surfaceElevated)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 28)
                            .allowsHitTesting(false)
                    }
                    if let agent = annotationAgent,
                       (agent.sceneAnnotations.draft?.context.sceneRelativePath == document.relativePath && agent.sceneAnnotations.draft?.editingID == nil)
                        || agent.sceneAnnotations.error != nil {
                        GeometryReader(projecting: { min(310, max(0, $0.width - 24)) }) { width in
                            VStack {
                                HStack {
                                    Spacer()
                                    EditorSceneAnnotationEditor(agent: agent, onAdded: onAnnotationAdded)
                                        .frame(width: width)
                                }
                                Spacer()
                            }
                            .padding(.top, 86)
                            .padding(.trailing, 12)
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .mask(RectangleShape())
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            if !isLoadingScene, viewportModel.meshEditing.isEnabled, showsMeshesTool {
                EditorMeshesDock(
                    viewport: viewportModel,
                    assets: inspectorViewModel.modelAssets(matching: "").filter {
                        URL(fileURLWithPath: $0.reference).pathExtension.lowercased() == "glb"
                    },
                    onChange: redrawViewport
                )
                .frame(maxWidth: .infinity)
            } else if !isLoadingScene, viewportModel.terrainEditing.isEnabled, !isAssetPreview, author?.usesAuthoringDock != true {
                EditorTerrainDockPanel(state: viewportModel.terrainEditing, onChange: redrawViewport)
                    .frame(maxWidth: .infinity)
            }
        }
        .overlay(anchor: .top) {
            let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
            let minimumWidth: Float = showsMeshesTool && displayMode == .threeD ? 374 : 248
            let iconCount = (isAssetPreview ? 1 : (annotationAgent == nil ? 4 : 5)) + (showsDecalTool ? 1 : 0) + (showsMeshesTool ? 2 : 0)
            if mobileWorkspace == nil || showMobileOptions {
                EditorViewportToolbar(
                    height: viewportToolbarHeight,
                    minimumWidth: showsMeshesTool || compact ? minimumWidth : 0,
                    iconSpace: Float((compact ? 28 : 26) * iconCount + 10)
                ) { layout in
                    EditorViewportActionRow { help in
                        toolbar(layout: layout, help: help)
                    }
                }
                .padding(.top, mobileWorkspace == nil ? 0 : 56)
            }
        }
    }

    private var playViewport: some View {
        VStack(spacing: 0) {
            #if os(Windows) || os(macOS) || os(Linux)
                EditorPlaytestToolbar(
                    controls: playtest,
                    onStop: onStop,
                    bonesVisible: showsBones,
                    onToggleBones: displayMode == .threeD ? { showsBones.toggle() } : nil
                )
                .zIndex(1)
            #else
                playToolbar
            #endif
            GeometryReader { geometry in
                ZStack(anchor: .bottomLeading) {
                    AdaptiveSceneView(
                        layout: nil,
                        frameCaptureLabel: EditorGameFrameCapture.gameLabel,
                        useSceneCameras: true,
                        isInteractive: isDocumentActive && playtest.inputEnabled,
                        make: configurePlayWorld,
                        updateContent: { world, deltaTime in
                            #if canImport(StudioProjectPreview)
                            publishPreview(world, deltaTime: Float(deltaTime))
                            #endif
                            world.getResource(EditorSkeleton3DOverlay.self)?.isEnabled = showsBones && displayMode == .threeD
                            if isDocumentActive {
                                _ = updateSession(deltaTime: deltaTime, playing: true)
                                if let warning = sequencePlayer.advance(world: world, delta: Double(deltaTime)) { runtimeWarnings = [warning] }
                            }
                            updatePlayMeshCollisionIssue(in: world)
                            playtest.refresh()
                        }
                    )
                    #if os(Windows) || os(macOS) || os(Linux)
                        .onPrepareRenderedFrame { world, texture in
                            playtest.prepareFrame(world: world, texture: texture)
                        }
                    #endif
                    .id(trackedScenePlay?.id)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    playStatusBar
                    #if os(Windows) || os(macOS) || os(Linux)
                        EditorPlaytestOverlay(controls: playtest, size: geometry.size)
                    #else
                        sceneControls(size: geometry.size)
                    #endif
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .mask(RectangleShape())
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
    }

    #if canImport(StudioProjectPreview)
    private func disableCustomParticles(_ source: any SceneTimelinePreview, world: World, ids: [String: Entity.ID]) {
        for id in source.customEmitterIDs {
            guard let runtimeID = ids[id], let entity = world.getEntityByID(runtimeID),
                  var emitter = entity.components[ParticleEmitter3D.self], !emitter.isPaused else { continue }
            emitter.isPaused = true
            entity.components[ParticleEmitter3D.self] = emitter
        }
    }

    private func publishPreview(_ world: World, deltaTime: Float) {
        guard let preview = world.getResource(ProjectViewport.self) else {
            return
        }
        let p = viewportModel.threeDPosition
        let f = viewportModel.front3D
        let text = isPlayingThisDocument || viewportModel.sceneContent.isEmpty ? document.content : viewportModel.sceneContent
        if let source = preview as AnyObject as? any SceneTimelinePreview {
            if isPlayingThisDocument {
                source.setPreviewTime(sequencePlayer.elapsed, sequenceID: cinematicPreview?.sequenceID)
            } else {
                let sample = viewportModel.timelineSample
                source.setPreviewTime(sample?.time, sequenceID: sample?.sequence ?? cinematicPreview?.sequenceID)
                disableCustomParticles(source, world: world, ids: viewportModel.entitiesByEditorID)
                viewportModel.timelineSource = source
            }
        }
        let warning = preview.update(document: text, position: [p.x, p.y, p.z], direction: [f.x, f.y, f.z], delta: deltaTime)
        if projectWarning != warning { projectWarning = warning }
    }
    #endif

    func configurePlayWorld(_ app: inout AppWorlds) {
        let project = Result { try loadScenePlayProject() }
        let inputActions = (try? project.get())?.inputActions ?? playRuntime?.inputActions ?? []
        guard configureSceneViewApp(&app, inputActions: inputActions) else {
            return
        }
        // Draws scene overlays into the game frame, so Play and captured frames match.
        app.addPlugin(ViewportUIOverlayPlugin())
        app.addPlugin(ScenePanelPlugin())
        performanceSession.attach(app, title: document.title)
        #if os(Windows) || os(macOS) || os(Linux)
            playtest.attach(inspector: inspectorViewModel, onEntitySelected: onSceneInspectorRequested ?? onEntitySelected)
            playtest.attach(world: app.main)
            playtest.attachPlaytest(to: app)
            playtest.setPerformanceAction(
                target: performanceSession.targetID,
                open: playPerformancePresenter.map { presenter in
                    { [weak presenter] targetID in presenter?.presentGamePerformance(targetID) }
                }
            )
        #endif
        var runtimeInstalled = true
        do {
            try playRuntime?.install(in: &app)
            #if os(Windows) || os(macOS) || os(Linux)
                if let project = try project.get(),
                    let plugins = try? EditorAdaScriptRuntimePluginResolver.resolve(project.runtime.plugins), plugins.contains(.audio) {
                    app.addPlugin(plugins.audioPlugin(isolatedOutput: true))
                }
            #else
                _ = try project.get()
            #endif
        } catch {
            runtimeWarnings = [error.localizedDescription]
            runtimeInstalled = false
        }
        guard let model = EditorSceneFileLoader.model(from: document.content) else {
            runtimeWarnings = ["Unable to play scene: invalid scene document."]
            return
        }
        let sourceURL = document.absolutePath.map { URL(fileURLWithPath: $0) }
        let assets = resourceRootURL ?? sourceURL?.deletingLastPathComponent() ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let reportsLoad = runtimeInstalled
        app.addPlugin(EditorAdaScriptRuntimeEntryPlugin(
            sceneModel: model,
            assetsDirectory: assets,
            sourceURL: sourceURL,
            recordsAchievement: false,
            trackedScenePlay: trackedScenePlay,
            onInitialSceneLoaded: { result in
                if reportsLoad { runtimeWarnings = result.warnings }
                if reportsLoad, result.warnings.isEmpty, sourceURL != nil {
                    EditorAchievementBootstrap.center?.record(EditorAchievementRules.playedScene(model, adaScript: playRuntime != nil))
                }
            },
            csgProducts: document.csgPlayProducts,
            onInitialScenePrepared: { world, result in
                let sequence = model.cinematics?.first(where: { $0.id == cinematicPreview?.sequenceID }) ?? model.cinematics?.first
                #if canImport(StudioProjectPreview)
                if let source = world.getResource(ProjectViewport.self) as AnyObject? as? any SceneTimelinePreview {
                    disableCustomParticles(source, world: world, ids: result.entitiesByEditorID)
                }
                #endif
                sequencePlayer.bind(sequence, model: model, world: world, result: result)
            }
        ))
    }

    @MainActor
    static func uiProjectRoot(from resourceRoot: URL) -> URL {
        var candidate = resourceRoot
        // Foundation maps the parent of "/" to "/../", so comparing with the parent never ends the walk
        // for a project that has no marker file in any ancestor (a temporary folder, for example).
        while candidate.standardizedFileURL.pathComponents.count > 1 {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent(".ada/project.json").path)
                || FileManager.default.fileExists(atPath: candidate.appendingPathComponent("Package.swift").path) {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent().standardizedFileURL
            guard parent.pathComponents.count < candidate.pathComponents.count else { break }
            candidate = parent
        }
        return resourceRoot
    }

    @MainActor
    static func assetDirectories(for resourceRoot: URL) throws -> ProjectDirectories {
        let assets = resourceRoot.standardizedFileURL
        let source = assets.deletingLastPathComponent()
        let projectRoot = uiProjectRoot(from: assets)
        if FileManager.default.fileExists(atPath: ProjectSystem.metadataURL(forProjectAt: projectRoot).path) {
            let project = try ProjectSystem.loadProject(at: projectRoot)
            if let identifier = try EditorProjectStorageIdentity.resolve(project) {
                return try ProjectDirectories(source: projectRoot, assetsDirectory: assets, storageIdentifier: identifier)
            }
        }
        return ProjectDirectories(source: source, assetsDirectory: assets)
    }

    private func loadScenePlayProject() throws -> AdaProject? {
        guard let resourceRootURL else {
            return nil
        }
        let projectRoot = Self.uiProjectRoot(from: resourceRootURL)
        guard FileManager.default.fileExists(atPath: ProjectSystem.metadataURL(forProjectAt: projectRoot).path) else {
            return nil
        }
        return try ProjectSystem.loadProject(at: projectRoot)
    }

    private func configureSceneViewApp(_ app: inout AppWorlds, inputActions: [InputAction] = []) -> Bool {
        let span = AdaTrace.startSpan("AdaEditor.SceneViewport.configureApp")
        defer { span.end() }
        app.runtimeLogSource = isPlayingThisDocument ? "Game" : "Editor"
        if let resourceRootURL {
            Self.installUIRuntime(in: app.main, resourceRoot: resourceRootURL, catalog: uiCatalog, sessionViewer: sessionViewer != nil)
        }

        EditorComponentRegistry.registerBuiltIns()
        app.addPlugin(TransformPlugin())
        app.addPlugin(InputPlugin(actions: inputActions))
        app.addPlugin(RenderWorldPlugin())
        app.addPlugin(EventsPlugin())
        app.addPlugin(CameraPlugin())
        if let sessionViewer {
            guard let directories = sessionViewer.directories else {
                return false
            }
            app.main.insertResource(EditorSessionSceneAssets(root: directories.assetsDirectory))
            app.addPlugin(AssetsPlugin(directories: directories))
        } else if let resourceRootURL {
            do {
                app.addPlugin(AssetsPlugin(directories: try Self.assetDirectories(for: resourceRootURL)))
            } catch {
                runtimeWarnings = [error.localizedDescription]
                RuntimeLogStore.shared.append(level: "error", label: "AdaScript", message: error.localizedDescription)
                return false
            }
        } else {
            app.addPlugin(AssetsPlugin(filePath: #filePath))
        }
        app.addPlugin(VisibilityPlugin())
        app.addPlugin(SpritePlugin())
        app.addPlugin(Mesh2DPlugin())
        app.addPlugin(Model3DPlugin())
        app.addPlugin(EditorSkeleton3DPlugin())
        app.addPlugin(SpinePlugin())
        app.addPlugin(TextPlugin())
        app.addPlugin(ScenePlugin())
        // The editing camera is the editor's own; scene cameras are only driven while the scene plays.
        if isPlayingThisDocument { app.addPlugin(Camera2DControllerPlugin()) }
        Self.configureSimulation(in: app, isPlaying: isPlayingThisDocument)
        app.addPlugin(TileMapPlugin())
        app.addPlugin(Core2DPlugin())
        let core3D = Core3DPlugin(includes2D: true)
        let cacheEditShadows = !isPlayingThisDocument && !isAssetPreview
        app.addPlugin(cacheEditShadows ? core3D.cachingStudioEditShadows() : core3D)
        if !isPlayingThisDocument { app.addPlugin(ScenePanelPlugin(interactive: false)) }
        #if os(macOS) || os(Windows) || os(iOS)
        if cacheEditShadows && sessionViewer == nil {
            #if os(iOS)
            let isPhoneWorkspace = mobileWorkspace != nil
            #endif
            app.main.insertResource(SceneViewQualitySource { [weak model = viewportModel, loading = $isLoadingScene] in
                guard model?.displayMode == .threeD, !loading.wrappedValue else {
                    return nil
                }
                #if os(iOS)
                // Only camera navigation adapts to completed frame times. Stopping
                // restores full resolution and the authored player is unaffected.
                return isPhoneWorkspace ? SceneViewQuality(mode: .auto, target: MobileEditorFramePacingPlugin.target) : nil
                #else
                return EditorSettingsWindowViewModel.appliedQuality
                #endif
            })
        }
        #endif
        #if os(Windows)
            if cacheEditShadows && sessionViewer == nil {
                app.main.insertResource(SceneViewFrameReuse { [weak model = viewportModel, weak presentation = viewportPresentation] in
                    guard let model, model.canReusePlayPreview, let presentation,
                          let annotations = presentation.presentedAnnotations else { return false }
                    return annotations.revision == presentation.revision
                        && annotations.theme == presentation.annotationTheme
                        && annotations.brushRevision == model.terrainEditing.brushRevision
                })
            }
        #endif
        app.addPlugin(Light2DPlugin())
        app.addPlugin(UpscalePlugin())
        #if canImport(StudioProjectPreview)
        if let assets = resourceRootURL, sessionViewer == nil, !isAssetPreview,
           let preview = ProjectViewport(assets: assets, document: document.content, playing: isPlayingThisDocument, app: &app) {
            app.main.insertResource(preview)
        }
        #endif
        return true
    }

    @MainActor
    static func installUIRuntime(in world: World, resourceRoot: URL, catalog: UICatalog, sessionViewer: Bool) {
        let runtime = UIComponentRuntime(resourceRoot: resourceRoot, catalog: catalog)
        if !sessionViewer {
            runtime.enableAdaScript(sourceRoot: uiProjectRoot(from: resourceRoot))
        }
        world.insertResource(UIComponentRuntimeResource(runtime))
    }

    @MainActor
    static func configureSimulation(in app: AppWorlds, isPlaying: Bool) {
        // Edit worlds render authored transforms without creating simulation bodies.
        guard isPlaying else {
            return
        }
        app.addPlugin(ScriptableObjectPlugin())
        app.addPlugin(Physics2DPlugin())
        app.addPlugin(Physics3DPlugin())
    }

    private func viewportSceneOverlay(fitsInlineTools: Bool) -> some View {
        let usesFloatingTools = AdaEngineStyleLayoutSpec.usesCompactWorkspace && !isAssetPreview && !fitsInlineTools
        return ZStack(anchor: .topLeading) {
            if activeCinematicPreview == nil {
            viewportGridLayer
            EditorSceneUIPreviewSurface(viewportModel: viewportModel)
            viewportGizmoLayer
            viewportCoordinateRulerLayer
            if displayMode == .threeD {
                if !isAssetPreview, sessionViewer == nil {
                    EditorNavigationGauge(viewport: viewportModel, floatingTools: usesFloatingTools)
                }
                if mobileWorkspace != nil {
                    GeometryReader(projecting: { min(72, $0.height - 132) }) { diameter in
                        // Keep the compass between the two touch toolbars.
                        if diameter >= 42, !showMobileOptions {
                            let scale = diameter / EditorSceneViewportOrientationCompass.diameter
                            EditorSceneViewportOrientationCompass(viewportModel: viewportModel, presentation: viewportPresentation)
                                .scaleEffect(Vector2(scale, scale), anchor: .topTrailing)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .padding(.top, 62)
                                .padding(.trailing, 12)
                        }
                    }
                } else {
                    EditorSceneViewportOrientationCompass(viewportModel: viewportModel, presentation: viewportPresentation)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(12)
                        .padding(.top, usesFloatingTools ? 34 : 0)
                }
            }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func toolbar(layout: EditorViewportToolbarLayout, help: EditorViewportHelp) -> some View {
        if let width = layout.scrollingWidth {
            ScrollView(.horizontal, showsIndicators: true) {
                toolbarContents(layout: layout, help: help)
                    .frame(width: width)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: viewportToolbarHeight)
        } else {
            toolbarContents(layout: layout, help: help)
        }
    }

    private func toolbarContents(layout: EditorViewportToolbarLayout, help: EditorViewportHelp) -> some View {
        let compact = layout.compact
        let inline = usesInlineSceneControls(fits: layout.fitsInlineTools)
        let modeWidth = layout.modeWidth
        let compactModeLabels = modeWidth < 158 ? [EditorSceneViewportRenderingMode.shadedWireframe.rawValue: "Wireframe overlay"] : [:]
        return HStack(spacing: compact ? 2 : 8) {
            if inline {
                sceneControls(inline: true)
                    .fixedSize(horizontal: true, vertical: false)
            } else if !compact || displayMode != .threeD {
                Text(document.title)
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
            }
            if !inline && layout.fitsPath {
                #if !os(iOS)
                Text(document.relativePath)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
                #endif
            }
            Spacer(minLength: 0)
            if !isAssetPreview && sessionViewer == nil {
                entityMarkerVisibilityButton(compact: compact, help: help)
                if showsDecalTool {
                    EditorSceneToolbarButton(
                        title: "Edit decals",
                        symbol: "\u{E3F4}",
                        identifier: "AdaEditor.SceneViewport.Decals",
                        isSelected: viewportModel.decalEditing.enabled,
                        isEnabled: !isLoadingScene,
                        compact: compact
                    ) {
                        annotationAgent?.sceneAnnotations.stopSelecting()
                        viewportModel.setAnnotationMode(false)
                        viewportModel.setTerrainEditing(false)
                        viewportModel.setMeshEditing(false)
                        let enabled = !viewportModel.decalEditing.enabled
                        viewportModel.decalEditing.setEnabled(enabled)
                        if enabled { onSceneInspectorRequested?() }
                        redrawViewport()
                    }.viewportAction(help, tint: theme.editorColors.controlInfo)
                }
                if let agent = annotationAgent {
                    EditorSceneToolbarButton(
                        title: "Annotate element",
                        symbol: "\u{E3C9}",
                        identifier: "AdaEditor.SceneViewport.Annotate",
                        isSelected: agent.sceneAnnotations.isSelecting,
                        isEnabled: !isLoadingScene && agent.activeSessionID != nil && !agent.isSending,
                        compact: compact
                    ) {
                        agent.sceneAnnotations.toggleSelection()
                        viewportModel.setAnnotationMode(agent.sceneAnnotations.isSelecting)
                        redrawViewport()
                    }.viewportAction(help, tint: theme.editorColors.controlWarning)
                }
                EditorSceneToolbarButton(
                    title: viewportModel.terrainEditing.isEnabled ? "Finish terrain editing" : "Edit Terrain",
                    symbol: "\u{E564}",
                    identifier: "AdaEditor.SceneViewport.Terrain",
                    isSelected: viewportModel.terrainEditing.isEnabled,
                    isEnabled: !isLoadingScene,
                    compact: compact
                ) {
                    annotationAgent?.sceneAnnotations.stopSelecting()
                    viewportModel.setMeshEditing(false)
                    let enabled = !viewportModel.terrainEditing.isEnabled
                    if enabled { selectViewportMode(.threeD) }
                    if let author, author.usesAuthoringDock {
                        if enabled { author.showTerrainDock(viewportModel) } else { author.showBottomPanel = false }
                    } else {
                        viewportModel.setTerrainEditing(enabled)
                    }
                    redrawViewport()
                }.viewportAction(help, tint: theme.editorColors.controlPositive)
            }
            if !isAssetPreview && sessionViewer == nil {
                EditorSceneToolbarButton(
                    title: "Paint meshes",
                    symbol: "\u{E8F1}",
                    identifier: "AdaEditor.SceneViewport.MeshInstancing",
                    isSelected: viewportModel.terrainEditing.isEnabled && viewportModel.terrainEditing.dockTab == "Mesh Instancing",
                    isEnabled: !isLoadingScene,
                    compact: compact
                ) {
                    viewportModel.setMeshEditing(false)
                    selectViewportMode(.threeD)
                    if let author {
                        author.showTerrainDock(viewportModel, vegetation: true)
                    } else {
                        viewportModel.setTerrainEditing(true)
                        viewportModel.terrainEditing.dockTab = "Mesh Instancing"
                        viewportModel.terrainEditing.sourceTool = .scatter
                    }
                    redrawViewport()
                }.viewportAction(help, tint: theme.editorColors.controlInspect)
            }
            if showsMeshesTool { meshToolbarButtons(compact: compact, help: help) }
            if displayMode == .threeD {
                if !isPlayingThisDocument {
                    EditorEnumField(
                        cases: EditorSceneViewportRenderingMode.allCases.map(\.rawValue),
                        selection: Binding(
                            get: { viewportModel.renderingMode.rawValue },
                            set: { value in
                                guard let mode = EditorSceneViewportRenderingMode(rawValue: value) else {
                                    return
                                }
                                viewportModel.renderingMode = mode
                                if mode == .wireframe { viewportModel.decalEditing.setEnabled(false) }
                                viewportModel.applyCamera()
                                redrawViewport()
                            }
                        ),
                        accessibilityID: "AdaEditor.SceneViewport.RenderingMode",
                        labels: compactModeLabels,
                        compact: compact
                    ).frame(width: modeWidth)
                        .editorCommandHelp("Viewport shading", identifier: "AdaEditor.SceneViewport.RenderingMode.Tooltip")
                }
                skeletonVisibilityButton(compact: compact, help: help)
            }
            if !compact && !inline {
                Text(isPlayingThisDocument ? L10n.text("PLAY MODE") : isAssetPreview ? L10n.text("MODEL PREVIEW") : L10n.text("SCENE"))
                    .font(.system(size: 10))
                    .foregroundColor(isPlayingThisDocument ? theme.editorColors.purple : theme.editorColors.muted)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, compact ? 4 : 12)
        .frame(maxWidth: .infinity)
        .frame(height: viewportToolbarHeight)
        .background(theme.editorColors.surface)
    }

    @ViewBuilder
    private func meshToolbarButtons(compact: Bool, help: EditorViewportHelp) -> some View {
        EditorSceneToolbarButton(
            title: "Edit meshes",
            symbol: "\u{E9FE}",
            identifier: "AdaEditor.SceneViewport.Meshes",
            isSelected: viewportModel.meshEditing.isEnabled,
            isEnabled: !isLoadingScene,
            compact: compact,
            size: meshToolbarTouchSize
        ) {
            annotationAgent?.sceneAnnotations.stopSelecting()
            let enabled = !viewportModel.meshEditing.isEnabled
            if enabled { selectViewportMode(.threeD) }
            viewportModel.setMeshEditing(enabled)
            redrawViewport()
        }.viewportAction(help, tint: theme.editorColors.controlWarning)
        if displayMode == .threeD {
            EditorSceneToolbarButton(
                title: viewportModel.showsMeshColliders ? "Hide Colliders" : "Show Colliders",
                symbol: "\u{E3F4}",
                identifier: "AdaEditor.SceneViewport.MeshColliders",
                isSelected: viewportModel.showsMeshColliders,
                compact: compact,
                size: meshToolbarTouchSize
            ) {
                viewportModel.showsMeshColliders.toggle()
                redrawViewport()
            }.viewportAction(help, tint: theme.editorColors.controlPositive)
        }
    }

    private var showsMeshesTool: Bool {
        !isAssetPreview && !document.isReadOnly && resourceRootURL != nil
    }

    private var meshToolbarTouchSize: Float? {
        #if IOS || VISIONOS || ANDROID
            showsMeshesTool ? 44 : nil
        #else
            nil
        #endif
    }

    private var viewportToolbarHeight: Float {
        max(AdaEngineStyleLayoutSpec.workspaceHeaderHeight, meshToolbarTouchSize ?? 0)
    }

    private func entityMarkerVisibilityButton(compact: Bool, help: EditorViewportHelp) -> some View {
        EditorSceneToolbarButton(
            title: showsEntityMarkers ? "Hide object points" : "Show object points",
            symbol: "\u{E3B4}",
            identifier: "AdaEditor.SceneViewport.EntityMarkers",
            isSelected: showsEntityMarkers,
            compact: compact
        ) {
            showsEntityMarkers.toggle()
            viewportModel.showsEntityMarkers = showsEntityMarkers
            redrawViewport()
        }.viewportAction(help, tint: theme.editorColors.controlInfo)
    }

    private func skeletonVisibilityButton(compact: Bool, help: EditorViewportHelp) -> some View {
        EditorSceneToolbarButton(
            title: showsBones ? "Hide bones" : "Show bones",
            symbol: "\u{F891}",
            identifier: "AdaEditor.SceneViewport.Bones",
            isSelected: showsBones,
            compact: compact,
            action: { showsBones.toggle() }
        ).viewportAction(help, tint: theme.editorColors.controlWarning)
    }

    private var playToolbar: some View {
        HStack(spacing: 8) {
            Text(document.title)
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
            Spacer()
            if displayMode == .threeD {
                EditorSceneToolbarButton(
                    title: showsBones ? "Hide bones" : "Show bones",
                    symbol: "\u{F891}",
                    identifier: "AdaEditor.SceneViewport.Bones",
                    isSelected: showsBones,
                    tint: theme.editorColors.controlWarning,
                    size: 44,
                    action: { showsBones.toggle() }
                )
            }
            Text(L10n.text("PLAY MODE"))
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.purple)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(theme.editorColors.surface)
    }

    private func usesInlineSceneControls(fits: Bool) -> Bool {
        AdaEngineStyleLayoutSpec.usesCompactWorkspace && !isAssetPreview && fits
    }

    private func sceneControls(size: Size? = nil, inline: Bool = false) -> some View {
        EditorSceneViewportControls(
            activeTool: activeTool,
            displayMode: displayMode,
            isPlaying: isPlayingThisDocument,
            size: size,
            onPlay: { if !viewportModel.blocksEditing { onPlay?() } },
            onSelectDisplayMode: selectViewportMode,
            onSelectTool: selectTool,
            onStop: { onStop?() },
            showsEditingTools: !isAssetPreview && sessionViewer == nil && !isLoadingScene,
            showsPlayback: !isAssetPreview && sessionViewer == nil && !isLoadingScene,
            inline: inline,
            csgSnap: viewportModel.sceneModel?.hasCSG == true && !isAssetPreview && sessionViewer == nil ? viewportModel.csgPreview.snapsToGrid : nil,
            onToggleCSGSnap: { viewportModel.csgPreview.snapsToGrid.toggle() }
        )
    }

    private var sessionHost: EditorSessionController? {
        let session = EditorSessionController.shared
        guard let owner = session.ownerProject, let path = document.absolutePath,
              URL(fileURLWithPath: path).standardizedFileURL.pathComponents.starts(with: owner.standardizedFileURL.pathComponents) else {
            return nil
        }
        return session
    }

    private func updateSession(deltaTime: Float, playing: Bool) -> Bool {
        let participants = sessionViewer?.participants ?? sessionHost?.participants ?? []
        if !playing { updateSessionCameras(participants, deltaTime: deltaTime) }
        if let sessionViewer {
            let follows = sessionViewer.following != nil
            sessionViewer.updateView(viewportModel, scene: document.relativePath, selected: viewportModel.selectedEditorID, deltaTime: deltaTime)
            return follows
        }
        guard let sessionHost else {
            return false
        }
        let follows = sessionHost.following != nil && !playing
        sessionHost.updateView(
            model: viewportModel,
            scene: document.relativePath,
            selected: viewportModel.selectedEditorID,
            playing: playing,
            deltaTime: deltaTime
        )
        return follows
    }

    private func updateSessionCameras(_ participants: [EditorSessionParticipant], deltaTime: Float) {
        let scene = document.relativePath
        if displayedSessionScene != scene {
            displayedSessionScene = scene
            displayedSessionCameras.removeAll()
        }
        var next: [UUID: EditorSessionCamera] = [:]
        for participant in participants {
            guard let pose = participant.presence, pose.scene == scene else { continue }
            next[participant.id] = if let displayed = displayedSessionCameras[participant.id] {
                EditorSessionViewportCamera.smooth(from: displayed, to: pose.camera, deltaTime: deltaTime)
            } else {
                pose.camera
            }
        }
        if displayedSessionCameras != next { displayedSessionCameras = next }
    }

    private func sessionCameraLayer(_ participants: [EditorSessionParticipant]) -> some View {
        let cameras = displayedSessionCameras
        return Canvas { context, size in
            EditorSessionCameraOverlay.draw(participants, cameras: cameras, scene: document.relativePath, in: &context, model: viewportModel, size: size)
        }
        .allowsHitTesting(false)
    }

    private var viewportGridLayer: some View {
        GeometryReader { proxy in
            // A declaration is required inside AdaUI's result builder.
            // swiftlint:disable:next redundant_discardable_let
            let _ = viewportModel.setViewportSize(proxy.size)
            EditorViewportDrawingLayer(viewportModel: viewportModel, presentation: viewportPresentation, kind: .grid)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private var viewportGizmoLayer: some View {
        GeometryReader { proxy in
            EditorViewportDrawingLayer(viewportModel: viewportModel, presentation: viewportPresentation, kind: .gizmos)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            EditorViewportStatusLabel(
                presentation: viewportPresentation,
                viewportModel: viewportModel,
                warning: ([projectWarning].compactMap { $0 } + document.loadSummary.warnings + runtimeWarnings).first,
                entityCount: document.loadSummary.entityCount
            )
                .font(.system(size: 11))
                .foregroundColor(statusColor)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface.opacity(0.88)))
            Spacer()
        }
        .padding(.leading, 52)
        .padding(.trailing, 12)
        .padding(.bottom, 12)
    }

    private var playStatusBar: some View {
        HStack(spacing: 8) {
            Text(playStatusText)
                .font(.system(size: 11))
                .foregroundColor(playStatusColor)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface.opacity(0.88)))
            Spacer()
        }
        .padding(12)
    }

    private var playStatusText: String {
        if let playMeshCollisionIssue {
            return playMeshCollisionIssue
        }
        let warnings = [projectWarning].compactMap { $0 } + document.loadSummary.warnings + runtimeWarnings
        if let firstWarning = warnings.first {
            return "Play warning: \(firstWarning)"
        }

        return "Playing \(document.loadSummary.entityCount) entities"
    }

    private var statusColor: Color {
        ([projectWarning].compactMap { $0 } + document.loadSummary.warnings + runtimeWarnings).isEmpty ? theme.editorColors.muted : theme.editorColors.purple
    }

    private var playStatusColor: Color {
        playMeshCollisionIssue == nil && ([projectWarning].compactMap { $0 } + document.loadSummary.warnings + runtimeWarnings).isEmpty ? theme.editorColors.muted : theme.editorColors.purple
    }

    private func updatePlayMeshCollisionIssue(in world: World) {
        var warning: String?
        for owner in world.performQuery(meshCollisionOwners) {
            guard let status = owner.components[SceneMeshCollisionStatus.self], let error = status.error else { continue }
            warning = status.isStale
                ? L10n.text("Mesh collider for \(owner.name) is out of date: \(error)")
                : L10n.text("Mesh collision on \(owner.name): \(error)")
            break
        }
        if playMeshCollisionIssue != warning {
            playMeshCollisionIssue = warning
        }
    }

    var showsDecalTool: Bool {
        #if os(Windows) || os(macOS) || os(Linux)
        displayMode == .threeD && !isAssetPreview && !document.isReadOnly && resourceRootURL != nil
            && Decal3D.isSupported && viewportModel.renderingMode != .wireframe
        #else
        false
        #endif
    }

    private func selectViewportMode(_ mode: EditorSceneViewportDisplayMode) {
        if mode == .twoD {
            viewportModel.setTerrainEditing(false)
            viewportModel.decalEditing.setEnabled(false)
        }
        displayMode = mode
        viewportModel.setDisplayMode(mode)
        redrawViewport()
    }

    @MainActor
    @discardableResult
    static func synchronizePlayCamera(in world: World) -> Bool {
        guard let displayCameraEntity = world.getEntities().first(where: {
            $0.name == "SceneView_Camera" && $0.components[Camera.self] != nil && $0.components[Transform.self] != nil
        }) else {
            return false
        }
        let authoredCameraEntity = world.getEntities()
            .filter {
                $0.id != displayCameraEntity.id
                    && $0.name != "SceneView_Camera"
                    && $0.components[Camera.self]?.isActive == true
                    && $0.components[Transform.self] != nil
            }
            .max(by: { ($0.components[Camera.self]?.renderOrder ?? 0) < ($1.components[Camera.self]?.renderOrder ?? 0) })
        guard
            let authoredCameraEntity,
            let authoredCamera = authoredCameraEntity.components[Camera.self],
            let authoredTransform = authoredCameraEntity.components[Transform.self],
            var displayCamera = displayCameraEntity.components[Camera.self]
        else {
            return false
        }

        displayCamera.projection = authoredCamera.projection
        let size = displayCamera.logicalViewport.rect.size
        if size.width > 0, size.height > 0 {
            // Authored 2D cameras may not have a window viewport of their own.
            // Fit every projection to the display target before Play renders it.
            displayCamera.projection.updateView(width: size.width, height: size.height)
        }
        displayCamera.isActive = true
        displayCamera.backgroundColor = authoredCamera.backgroundColor
        displayCamera.clearFlags = authoredCamera.clearFlags
        displayCamera.renderOrder = authoredCamera.renderOrder
        do {
            try displayCamera.setPostEffect(authoredCamera.postEffect)
        } catch {
            try? displayCamera.setPostEffect(nil)
        }
        displayCameraEntity.components += displayCamera
        displayCameraEntity.components += authoredTransform

        let defaultGraphLabel: RenderGraph.Label =
            switch authoredCamera.projection {
            case .perspective:
                .main3D
            case .orthographic,
                .custom:
                .main2D
            }
        let renderGraph = authoredCameraEntity.components[CameraRenderGraph.self]
            ?? CameraRenderGraph(subgraphLabel: defaultGraphLabel, inputSlot: "view")
        displayCameraEntity.components += renderGraph
        if let environment = authoredCameraEntity.components[Environment3D.self] {
            displayCameraEntity.components += environment
        } else {
            world.remove(Environment3D.self, from: displayCameraEntity.id)
        }
        return true
    }

    private func focusMobileSelection() {
        guard let id = viewportModel.selectedEditorID,
              let point = viewportModel.gizmoWorldMatrix(for: id)?.origin else { return }
        if displayMode == .twoD {
            viewportModel.twoDCenter = Vector2(point.x, point.y)
        } else {
            viewportModel.threeDPosition = point - viewportModel.front3D * 6
        }
        viewportModel.applyCamera()
        redrawViewport()
    }

    private func selectTool(_ tool: EditorSceneViewportTool) {
        annotationAgent?.sceneAnnotations.stopSelecting()
        viewportModel.setAnnotationMode(false)
        viewportModel.setTerrainEditing(false)
        activeTool = tool
        viewportModel.setActiveTool(tool)
        redrawViewport()
    }

    private func viewportMessage(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr(title))
                .font(.system(size: 13))
                .foregroundColor(theme.editorColors.text)
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
