@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

enum EditorAdaScriptProjectBuildOutcome: Sendable {
    case success(EditorAdaScriptProjectBuildArtifact)
    case projectFailure(ProjectSystemError)
    case adaScriptFailure(EditorAdaScriptProjectBuildError)
    case failure(String)
}

@Observable
@MainActor
final class EditorViewModel {
    #if os(macOS) || os(Windows) || os(Linux)
        let shaderSession = EditorShaderSession()
    #endif
    let studioTools = EditorStudioToolHost()
    var studioToolTabs: [EditorStudioToolLauncher] = []
    var activeStudioToolTab: EditorStudioToolLauncher?
    let performance = EditorPerformanceModel()
    let movieMaker: EditorMovieMakerModel
    let cinematic = EditorCinematicViewModel()
    let tests = EditorTestExplorer()
    let terminals = EditorTerminalWorkspace()
    #if canImport(Network) || os(Windows)
        let playerSession = EditorPlayerSession()
    #endif
    var playerPairingWindow: UIWindow?
    #if os(macOS) || os(Windows)
        @ObservationIgnored weak var cliHostWindow: UIWindow?
    #endif
    let debugger = EditorDebugger()
    let textSearch = EditorTextSearchModel()
    var showsNotifications = false
    var notificationTab: EditorNotificationTab = .notifications
    var notificationWorkspaceRunID: String?
    var retryingFailure: EditorProjectRecovery?
    var recoveryLog: [EditorWorkspaceLogLine]?
    var preparingWorkspace = false
    var reportingBootstrapFailure = false
    let project: EditorProjectReference?
    let interface: EditorInterfaceState
    let libraries = EditorLibrariesViewModel()
    var toolbar: EditorToolbarViewModel
    var toolStrip: EditorToolStripViewModel
    var projectSidebar: EditorProjectSidebarViewModel
    var workbench: EditorWorkbenchViewModel
    var inspectorSidebar: EditorInspectorSidebarViewModel
    var animationPanel: EditorAnimationPanelViewModel
    var agent: EditorAgentViewModel
    var sourceControl: EditorSourceControlViewModel
    var footer: EditorFooterViewModel
    var showsDebugOverlay: UIDebugOverlayMode?
    var activeOutputTab: String
    var workspaceStatus: EditorWorkspaceStatus {
        didSet {
            if case .failed(let message) = workspaceStatus, workspaceStatus != oldValue, notificationWorkspaceRunID == nil, !reportingBootstrapFailure {
                reportProjectError(message)
            }
        }
    }
    var packageModel: SwiftPackageModel? {
        didSet { projectSidebar.swiftPackage = projectSidebar.usesSwiftPM ? packageModel : nil }
    }
    var projectBuildSystem: AdaProjectBuildSystem?
    var projectBuildSystemError: String?
    var isChangingProjectBuildSystem = false
    /// Counts and per-test results of the latest AdaScript test run; nil before the first run.
    var adaScriptTestSummary: EditorAdaScriptTestSummary?
    var gameLogLines: [EditorWorkspaceLogLine] = []
    var activeLogSource = "Game"
    @ObservationIgnored var runtimeLogCursor = 0
    var workspaceOutputIsGame = false
    var outputLines: [EditorWorkspaceLogLine]
    var buildActivity: EditorBuildActivity?
    var problems: [EditorDiagnostic]
    var symbolReferences: [EditorSourceReference]
    var selectedRunProduct: String?
    let buildTargets = EditorBuildTargetsModel()
    var androidConfiguration = EditorAndroidConfiguration.load(engineRoot: EditorAndroidConfiguration.studioEngineRoot)
    var androidTargets: [EditorAndroidTarget] = []
    var androidStatus = "Refresh to find Android devices and emulators."
    var selectedAndroidTargetID: String?
    var androidRunningSession: EditorAndroidRunSession?
    @ObservationIgnored var androidDiscoveryTask: Task<Void, Never>?
    #if os(macOS) || os(Windows) || os(Linux)
        @ObservationIgnored var androidRunner: EditorProcessRunner?
        @ObservationIgnored var androidTools: EditorAndroidTools?
    #endif
    #if os(macOS) && canImport(GravityAOT)
    let appleDestinations = EditorAppleDestinations()
    var appleBuildActive = false
    #endif
    var selectedRunDestination: EditorRunDestination
    var dependencyLocation = ""
    var dependencyRequirement = #"from: "1.0.0""#
    var dependencyStatusMessage = ""
    var projectXR = ProjectOpenXR()
    var projectDisplayNameText = ""
    var projectBundleIdentifierText = ""
    var projectMainSceneText = ""
    var projectResourceRootsText = ""
    var projectIncludedFiles: [String] = []
    var projectExcludedFiles: [String] = []
    var projectRunArgumentsText = ""
    var projectSettingsStatusMessage = ""
    var selectedTestFilter: String
    var playModeState: EditorPlayModeState
    @ObservationIgnored var csgPlayPreparation: Task<Void, Never>?
    var trackedScenePlay: EditorTrackedScenePlay?
    var isNewFileDialogPresented = false
    #if os(Windows) || os(Linux)
        let extensions = EditorStudioExtensionViewModel()
    #endif
    var pendingDeleteProjectItem: EditorProjectSidebarViewModel.Item?
    var newFileKind = EditorNewFileKind.scene
    var isNewFileKindPreselected = false
    var newFileName = ""
    var newFileDestinationRelativePath = ""
    var newFileErrorMessage: String?
    var requestedSettingsSection: EditorSettingsSection?
    var requestedSettingsPage: String?
    var settingsPresentationToken = 0
    var scenePlayRuntime: EditorScenePlayRuntime?

    var showLeftPanel = true
    var showRightPanel = false
    var showBottomPanel = false {
        didSet {
    var studioAuthoringTool: EditorStudioAuthoringTool = .audioMixer
    let audioMixer = EditorAudioMixerSession()
            if !showBottomPanel { leaveAuthoringTool() }
        }
    }

    @ObservationIgnored private var sceneDocks: [String: SceneDockState] = [:]
    var isSessionPanelPresented = false
    @ObservationIgnored var tweaksStorage: EditorTweaksViewModel?

    @ObservationIgnored
    let workspaceService: any SwiftPMWorkspaceServicing
    @ObservationIgnored
    var sourceControlService: any GitRepositoryServicing
    @ObservationIgnored
    let fileManager: FileManager
    @ObservationIgnored
    let previewBuilder: EditorPreviewBuilder
    @ObservationIgnored
    let adaScriptPreviewBuilder: EditorAdaScriptPreviewBuilder
    @ObservationIgnored
    let externalURLOpener: @MainActor (URL) -> Bool
    @ObservationIgnored
    let previewLibrary = EditorPreviewDynamicLibrary()
    @ObservationIgnored
    var workspaceTask: Task<Void, Never>? {
        didSet {
            if workspaceTask == nil, swiftPackageRefreshPending {
                Task { [weak self] in self?.refreshPendingSwiftPackageTargets() }
            }
        }
    }
    @ObservationIgnored var swiftPackageRefreshPending = false
    @ObservationIgnored
    var sourceControlTask: Task<Void, Never>?
    @ObservationIgnored
    var previewTask: Task<Void, Never>?
    @ObservationIgnored
    var previewBuildGeneration = 0
    #if os(macOS) || os(Windows)
        var windowPlayer: WindowPlaySession?
        @ObservationIgnored var buildingWindowPlayer = false
        @ObservationIgnored var reloadAfterPlayerBuild = false
    #endif
    @ObservationIgnored
    var adaScriptRuntimeWindow: UIWindow?
    @ObservationIgnored
    var nativeAdaScriptLauncher: (@MainActor (EditorAdaScriptProjectBuildArtifact, String) throws -> Void)?
    @ObservationIgnored
    var nativeAdaScriptStopper: (@MainActor () -> Void)?
    @ObservationIgnored
    var adaScriptRuntimeControls: EditorGameWindowControls?
    @ObservationIgnored
    var adaScriptHotReloadTask: Task<Void, Never>?
    @ObservationIgnored
    var adaScriptHotReloadRevision = 0
    #if os(macOS) || os(Windows) || os(Linux)
        @ObservationIgnored
        var adaScriptWebServer: Process?
        @ObservationIgnored
        var adaScriptWebRunDirectory: URL?
        @ObservationIgnored
        var adaScriptWebExportRunner: EditorProcessRunner?
    #endif
    @ObservationIgnored
    var pendingWebRunURL: URL?
    @ObservationIgnored
    var completionTask: Task<Void, Never>?
    @ObservationIgnored
    var sourceAnalysisTasks: [String: Task<Void, Never>] = [:]
    var referenceTasks: [String: Task<Void, Never>] = [:]
    var referenceViewports: [String: Range<Int>] = [:]
    @ObservationIgnored
    var autosaveTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored
    let autosaveDelay: Duration
    @ObservationIgnored
    var didStartEditorSession = false
    @ObservationIgnored
    var projectFileWatcher: EditorProjectFileWatcher?
    @ObservationIgnored
    var lastRememberedProjectFile: String?
    @ObservationIgnored
    var latestSourceHoverKey: String?
    @ObservationIgnored
    var lastLoggedWorkspaceProgressPhase: SwiftPMWorkspaceBootstrapPhase?
    @ObservationIgnored
    var pendingWorkspaceStandardOutput = ""
    @ObservationIgnored
    var pendingWorkspaceStandardError = ""
    @ObservationIgnored
    var didReceiveStreamingWorkspaceOutput = false

    init(
        project: EditorProjectReference? = nil,
        startupData: EditorProjectStartupData? = nil,
        fileManager: FileManager = .default,
        workspaceService: any SwiftPMWorkspaceServicing = SwiftPMWorkspaceService(),
        sourceControlService: (any GitRepositoryServicing)? = nil,
        previewBuilder: EditorPreviewBuilder = EditorPreviewBuilder(),
        adaScriptPreviewBuilder: EditorAdaScriptPreviewBuilder = EditorAdaScriptPreviewBuilder(),
        externalURLOpener: @escaping @MainActor (URL) -> Bool = EditorPlatformFileActions.openInDefaultApplication,
        toolbar: EditorToolbarViewModel = EditorToolbarViewModel(),
        toolStrip: EditorToolStripViewModel = EditorToolStripViewModel(),
        projectSidebar: EditorProjectSidebarViewModel? = nil,
        workbench: EditorWorkbenchViewModel? = nil,
        inspectorSidebar: EditorInspectorSidebarViewModel = EditorInspectorSidebarViewModel(),
        animationPanel: EditorAnimationPanelViewModel = EditorAnimationPanelViewModel(),
        agent: EditorAgentViewModel? = nil,
        interface: EditorInterfaceState? = nil,
        sourceControl: EditorSourceControlViewModel = EditorSourceControlViewModel(),
        footer: EditorFooterViewModel = EditorFooterViewModel(),
        activeOutputTab: String = "Problems",
        workspaceStatus: EditorWorkspaceStatus = .idle,
        packageModel: SwiftPackageModel? = nil,
        outputLines: [EditorWorkspaceLogLine]? = nil,
        buildActivity: EditorBuildActivity? = nil,
        problems: [EditorDiagnostic] = [],
        symbolReferences: [EditorSourceReference] = [],
        selectedRunProduct: String? = nil,
        selectedRunDestination: EditorRunDestination? = nil,
        selectedTestFilter: String = "",
        playModeState: EditorPlayModeState = .editing,
        autosaveDelay: Duration = .milliseconds(350)
    ) {
        let savedProject =
            startupData?.metadata
            ?? project.flatMap {
                try? ProjectSystem.loadProject(at: URL(fileURLWithPath: $0.path, isDirectory: true), fileManager: fileManager)
            }
        let scriptableObjectSupport: EditorScriptableObjectCatalogLoader.Result? = project.flatMap { reference in
            if let startupData {
                return startupData.scriptSupport
            }
            guard let savedProject, savedProject.build.system.isAdaScript else {
                return nil
            }
            return try? EditorScriptableObjectCatalogLoader.load(
                project: savedProject,
                at: URL(fileURLWithPath: reference.path, isDirectory: true),
                fileManager: fileManager
            )
        }
        let sourceRootTarget = savedProject.flatMap { savedProject -> EditorProjectSidebarViewModel.SourceRootTarget? in
            guard savedProject.build.system.isAdaScript else {
                return nil
            }
            let moduleName = savedProject.runtime.moduleName.isEmpty ? (project?.name ?? "Sources") : savedProject.runtime.moduleName
            return EditorProjectSidebarViewModel.SourceRootTarget(
                relativePath: savedProject.paths.sources ?? "Sources",
                title: moduleName
            )
        }

        self.project = project
        self.movieMaker = EditorMovieMakerModel(projectURL: project.map { URL(fileURLWithPath: $0.path, isDirectory: true) })
        self.interface = interface ?? EditorInterfaceState(projectPath: project?.path)
        self.workspaceService = workspaceService
        let sourceControlProvider = project.map { EditorSourceControlProvider.load(in: URL(fileURLWithPath: $0.path, isDirectory: true)) } ?? .git
        self.sourceControlService = sourceControlService ?? sourceControlProvider.makeService()
        self.fileManager = fileManager
        self.previewBuilder = previewBuilder
        self.adaScriptPreviewBuilder = adaScriptPreviewBuilder
        self.externalURLOpener = externalURLOpener
        self.autosaveDelay = autosaveDelay
        self.toolbar = toolbar
        self.toolStrip = toolStrip
        self.projectSidebar =
            projectSidebar
            ?? EditorProjectSidebarViewModel(
                items: startupData?.items ?? Self.projectTreeItems(for: project, fileManager: fileManager),
                sourceRootTarget: sourceRootTarget,
                projectPath: project?.path
            )
        self.workbench = workbench ?? Self.defaultWorkbench(for: project)
        inspectorSidebar.scriptableObjectCatalog = scriptableObjectSupport?.descriptors ?? []
        EditorScriptComponentStore.shared.replace(with: scriptableObjectSupport?.dataComponents ?? [])
        self.inspectorSidebar = inspectorSidebar
        self.animationPanel = animationPanel
        self.agent = agent ?? EditorAgentViewModel(project: project, fileManager: fileManager)
        self.sourceControl = sourceControl
        sourceControl.provider = sourceControlProvider
        self.activeOutputTab = activeOutputTab
        self.footer = footer
        self.workspaceStatus = workspaceStatus
        self.packageModel = packageModel
        self.projectBuildSystem = savedProject?.build.system
        self.outputLines = outputLines ?? (project == nil ? AdaEngineStyleContent.logLines.map { EditorWorkspaceLogLine(text: $0) } : [])
        self.buildActivity = buildActivity
        self.problems = problems
        self.symbolReferences = symbolReferences
        self.selectedRunProduct = selectedRunProduct ?? savedProject?.activeBuildTarget?.product
        #if os(visionOS)
            self.selectedRunDestination = selectedRunDestination ?? .visionOS
        #elseif os(iOS)
            self.selectedRunDestination = selectedRunDestination ?? .iPadOS
        #elseif os(Windows)
            let savedDestination = savedProject.map { Self.editorRunDestination(from: $0.run.destination) }
            self.selectedRunDestination =
                selectedRunDestination
                ?? savedDestination.flatMap { EditorRunDestination.availableCases.contains($0) ? $0 : nil }
                ?? .windows
        #elseif os(Linux)
            self.selectedRunDestination = selectedRunDestination.flatMap { EditorRunDestination.availableCases.contains($0) ? $0 : nil } ?? .linux
        #else
            self.selectedRunDestination = selectedRunDestination ?? Self.editorRunDestination(from: savedProject?.run.destination ?? .macOS)
        #endif
        self.projectXR = savedProject?.openXR ?? ProjectOpenXR()
        self.projectDisplayNameText = savedProject?.project.displayName ?? savedProject?.project.name ?? project?.name ?? ""
        self.projectBundleIdentifierText = savedProject?.project.bundleIdentifier ?? ""
        self.projectMainSceneText = savedProject?.preferredEditorScene ?? ""
        self.projectResourceRootsText = savedProject?.paths.resourceRoots.joined(separator: "\n") ?? ""
        self.projectIncludedFiles = savedProject?.build.includedFiles ?? []
        self.projectExcludedFiles = savedProject?.build.excludedFiles ?? []
        self.projectRunArgumentsText = savedProject?.run.arguments.joined(separator: "\n") ?? ""
        self.scenePlayRuntime = scriptableObjectSupport?.playRuntime
        self.selectedTestFilter = selectedTestFilter
        self.playModeState = playModeState
        if let savedProject { self.buildTargets.refresh(savedProject) }
        self.projectSidebar.usesSwiftPM = savedProject?.build.system == .swiftpm
        self.projectSidebar.swiftPackage = self.projectSidebar.usesSwiftPM ? packageModel : nil
        self.inspectorSidebar.textureAssets = Self.textureAssets(from: self.projectSidebar.items)
        self.inspectorSidebar.tileMapAssets = Self.tileMapAssets(from: self.projectSidebar.items)
        self.inspectorSidebar.modelAssets = Self.modelAssets(from: self.projectSidebar.items)
        self.inspectorSidebar.shaderAssets = Self.shaderAssets(from: self.projectSidebar.items)
        #if os(macOS) || os(Windows) || os(Linux)
            self.configureShaderEditor()
        #endif
        self.inspectorSidebar.shaderGraphAssets = Self.shaderGraphAssets(from: self.projectSidebar.items)
        self.inspectorSidebar.sceneAssets = Self.sceneAssets(from: self.projectSidebar.items)
        self.inspectorSidebar.uiSourcePaths = Self.uiSourcePaths(from: self.projectSidebar.items)
        self.inspectorSidebar.uiSceneFiles = Self.uiSceneFiles(from: self.projectSidebar.items)
        self.inspectorSidebar.uiSourceContent = { [weak workbench = self.workbench] path in
            let target = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
            return workbench?.openDocuments
                .compactMap { document -> String? in
                    guard
                        case .ui(let ui) = document, let sourcePath = ui.absolutePath,
                        URL(fileURLWithPath: sourcePath).standardizedFileURL.resolvingSymlinksInPath() == target
                    else {
                        return nil
                    }
                    return ui.content
                }
                .first
        }
        self.toolbar.searchableItems = self.projectSidebar.items
        self.agent.setProjectFileChangedHandler { [weak self] relativePath in
            self?.handleAgentProjectFileChanged(relativePath: relativePath, fileManager: fileManager)
        }
        self.agent.setA2UIToolHandlers(
            apply: { [weak self] request in
                guard let self else { throw EditorAgentA2UIToolRequest.Failure("The project window was closed.") }
                return try self.applyChatTool(request)
            },
            undo: { [weak self] result in
                guard let self else { throw EditorAgentA2UIToolRequest.Failure("The project window was closed.") }
                return try self.undoChatTool(result)
            }
        )
        self.agent.setA2UIPreviewHandler { [weak self] path in
            guard let self, let item = self.projectSidebar.items.first(where: { $0.relativePath == path }) else {
                return
            }
            self.openProjectItem(item)
        }
        self.workbench.setActiveDocumentWillChangeHandler { [weak self] in
            self?.saveActiveDocumentIfNeeded()
        }
        self.workbench.onRevealAnimationInspector = { [weak self] in self?.presentSceneInspector() }
        self.workbench.setActiveDocumentChangedHandler { [weak self] in
            self?.revealAssetAnimatorIfNeeded()
            self?.synchronizeAgentSceneContext()
            self?.rememberDebugSource()
            self?.rememberActiveProjectDocument()
        }
        self.workbench.onSourceDocumentSaved = { [weak self] path in
            self?.sourceReferenceFilesDidChange([URL(fileURLWithPath: path, isDirectory: false)])
        }
        self.workbench.setDocumentEditedHandler { [weak self] documentID in
            self?.scheduleStudioToolReload(documentID: documentID)
            self?.updateDebugSource(documentID: documentID)
            self?.scheduleAutosave(documentID: documentID)
            self?.scheduleSourceAnalysis(documentID: documentID)
            if self?.workbench.textDocument(id: documentID)?.relativePath.lowercased().hasSuffix(".ada") == true {
                self?.scheduleAdaScriptHotReload()
            }
        }
        self.workbench.achievements = EditorAchievementBootstrap.center
        self.workbench.achievementResourceRoot = projectAssetsURL
        if let projectURL, let assetsURL = projectAssetsURL {
            self.workbench.configureAnimationAuthoring(projectURL: projectURL, assetsURL: assetsURL)
        }
        self.workbench.achievementAdaScriptProject = savedProject?.build.system.isAdaScript == true
        #if os(macOS) && canImport(GravityAOT)
        if selectedRunDestination == nil, let savedProject { restoreAppleDestination(savedProject) }
        #endif
        libraries.load(for: self)
        configureDebugger()
        if workbench == nil {
            if let startupData {
                lastRememberedProjectFile = startupData.savedDocumentPath
                if let item = startupData.restoredItem, let document = startupData.restoredDocument {
                    openProjectItem(item, preparedDocument: document)
                }
            } else {
                restoreProjectDocument()
            }
        }
        synchronizeAgentSceneContext()
    }
}
    var isStudioToolsSelected: Bool { toolStrip.activeLeftBottomTool == "tools" }
    var isTerrainToolSelected: Bool { isStudioToolsSelected && studioAuthoringTool == .terrain }
    var isShaderToolSelected: Bool { isStudioToolsSelected && studioAuthoringTool == .shaderEditor }

    func showStudioTools(_ tool: EditorStudioAuthoringTool? = nil) {
        if let tool {
            if tool != .terrain { leaveTerrainTool() }
            studioAuthoringTool = tool
        }
        if toolStrip.activeLeftBottomTool == "animator" { cinematic.stop() }
        toolStrip.activeLeftBottomTool = "tools"
        showBottomPanel = true
    }



extension EditorViewModel {
    private struct SceneDockState {
        let tool: String
        let tab: String
        let shown: Bool
        let isTimeline: Bool
        let sequence: String?
        let key: String?
        let time: Double
        let span: Double?
        let origin: Double
        if isTerrainToolSelected { leaveTerrainTool() }
    }

    func switchSceneDock(from previous: String?, to next: String?) {
        if let previous {
            sceneDocks[previous] = SceneDockState(
                tool: toolStrip.activeLeftBottomTool, tab: activeOutputTab, shown: showBottomPanel,
                isTimeline: cinematic.isOpen, sequence: cinematic.sequenceID, key: cinematic.selectedKey,
                time: cinematic.time, span: cinematic.visibleDuration, origin: cinematic.origin
            )
            sceneDocks = sceneDocks.filter { workbench.sceneDocument(id: $0.key) != nil }
            cinematic.stop()
        }
        let saved = next.flatMap { sceneDocks[$0] }
        cinematic.sequenceID = saved?.sequence
        cinematic.selectedKey = saved?.key
        cinematic.time = saved?.time ?? 0
        cinematic.origin = saved?.origin ?? 0
        cinematic.visibleDuration = saved?.span
        cinematic.message = nil
        if let saved, !isStudioToolsSelected {
            cinematic.isOpen = saved.isTimeline
            toolStrip.activeLeftBottomTool = saved.tool
            activeOutputTab = saved.tab
            showBottomPanel = saved.shown
        }
    }

    var usesAuthoringDock: Bool {
        #if os(macOS) || os(Windows) || os(Linux)
        workbench.activeSceneDocument != nil && workbench.animationAssetDocument == nil
        #else
        false
        #endif
    }

    func leaveAuthoringTool() {
        leaveTerrainTool()
    func leaveTerrainTool() {
        if let viewport = inspectorSidebar.numericViewport, viewport.terrainEditing.isEnabled {
            viewport.setTerrainEditing(false)
        }
    }

        cinematic.stop()
    }

    func showTerrainDock(_ viewport: EditorSceneViewportModel, vegetation: Bool = false) {
        viewport.setMeshEditing(false)
        if usesAuthoringDock && !viewport.hasTerrainSelection {
            viewport.setTerrainEditing(false)
        }
        if vegetation {
            viewport.terrainEditing.dockTab = "Mesh Instancing"
            viewport.terrainEditing.sourceTool = .scatter
        }
        if usesAuthoringDock {
            cinematic.stop()
            showStudioTools(.terrain)
            if !viewport.hasTerrainSelection {
                viewport.refreshTerrainSourceControls()
                return
            }
        }
        if viewport.terrainSourceEntity(for: viewport.selectedEditorID) == nil || (viewport.isMeshTerrainSource(for: viewport.selectedEditorID) && viewport.terrainEditing.dockTab == "Height Generator") {
            viewport.terrainEditing.dockTab = "Sculpt"
            viewport.terrainEditing.sourceTool = .sculpt
        }
        if usesAuthoringDock { viewport.editSelectedTerrain() }
        else { viewport.setTerrainEditing(true) }
    }
}
