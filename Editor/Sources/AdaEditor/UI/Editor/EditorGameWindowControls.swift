@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaInput
import Foundation
import Observation

enum EditorPlayInputMode: String, CaseIterable {
    case input = "Input"
    case twoD = "2D"
    case threeD = "3D"

    var pickingMode: EditorPlayPicking.Mode? {
        switch self {
        case .input: nil
        case .twoD: .twoD
        case .threeD: .threeD
        }
    }
}

enum EditorGameWindowSize: String, CaseIterable {
    case project = "Project size"
    case hd = "1280 × 720"
    case fullHD = "1920 × 1080"
    case portrait = "720 × 1280"
    case custom = "Custom"

    func size(projectSize: Size, customWidth: String, customHeight: String) -> Size? {
        switch self {
        case .project: return projectSize
        case .hd: return Size(width: 1280, height: 720)
        case .fullHD: return Size(width: 1920, height: 1080)
        case .portrait: return Size(width: 720, height: 1280)
        case .custom:
            guard
                let width = Int(customWidth), (320...4_096).contains(width),
                let height = Int(customHeight), (240...4_096).contains(height)
            else { return nil }
            return Size(width: Float(width), height: Float(height))
        }
    }
}

enum EditorPlayWindowMode: String, CaseIterable {
    case windowed = "Windowed"
    case maximized = "Maximized"
    case fullScreen = "Full Screen"

    static var supported: [Self] {
        #if os(Windows) || os(macOS) || os(Linux)
        allCases
        #else
        []
        #endif
    }

    var native: UIWindow.Mode {
        switch self {
        case .windowed: .windowed
        case .maximized: .fullScreenWindowed
        case .fullScreen: .fullscreen
        }
    }

    init(native: UIWindow.Mode) {
        switch native {
        case .windowed: self = .windowed
        case .fullScreenWindowed: self = .maximized
        case .fullscreen: self = .fullScreen
        }
    }
}

@Observable
@MainActor
final class EditorGameWindowControls {
    static let speeds: [Float] = [0.25, 0.5, 1, 1.5, 2]

    let inspection = EditorPlayInspectionModel()
    let picking = EditorPlayPicking()
    let stats = EditorPlaytestStats()
    let projectSize: Size
    private(set) var inputMode = EditorPlayInputMode.input
    private(set) var isPaused = false
    private(set) var isReady = false
    private(set) var speed: Float = 1
    private(set) var windowMode = EditorPlayWindowMode.windowed
    private(set) var isMuted = false
    private(set) var hasAudio = false
    private(set) var hasWindow = false
    private(set) var isSeparateProcess = false
    private(set) var performanceTarget: String?
    var isCustomSizeEditorPresented = false
    var showsSelectionIndicator = true
    var inputEnabled: Bool {
        get { inputMode == .input && !isPaused }
        set { setInputMode(newValue ? .input : .twoD) }
    }
    var selectedSize: EditorGameWindowSize = .project
    var customWidth: String
    var customHeight: String
    private(set) var windowSize: Size
    var customSizeIsValid: Bool {
        EditorGameWindowSize.custom.size(projectSize: projectSize, customWidth: customWidth, customHeight: customHeight) != nil
    }

    @ObservationIgnored private weak var window: UIWindow?
    @ObservationIgnored private weak var appWorlds: AppWorlds?
    @ObservationIgnored private var scriptPlugin: AdaScriptPlugin?
    @ObservationIgnored private var scriptableCatalog: AdaScriptObjectCatalog?
    @ObservationIgnored private var activeSources: [AdaScriptSource] = []
    @ObservationIgnored private var activeScriptableSchemas: [AdaScriptObjectSchema] = []
    @ObservationIgnored private weak var inspector: EditorInspectorSidebarViewModel?
    @ObservationIgnored private var onEntitySelected: (() -> Void)?
    @ObservationIgnored private var onOpenPerformance: ((String) -> Void)?
    @ObservationIgnored private var lastWindowedSize: Size
    @ObservationIgnored private weak var mutedAudioServer: AudioServer?
    @ObservationIgnored private var savedGain: Float?
    @ObservationIgnored private var pendingSelection: Task<Void, Never>?
    @ObservationIgnored private var pointerReleaseRequested = false
    @ObservationIgnored private weak var observedNavigator: SceneNavigator?
    #if os(macOS)
        @ObservationIgnored private var fullScreenExitObserver: (any NSObjectProtocol)?
        @ObservationIgnored private var pendingWindowMode: EditorPlayWindowMode?
    #endif
    @ObservationIgnored var statsTrigger = ViewProxy()

    init(projectSize: Size) {
        self.projectSize = projectSize
        self.windowSize = projectSize
        self.lastWindowedSize = projectSize
        self.customWidth = String(Int(projectSize.width))
        self.customHeight = String(Int(projectSize.height))
    }

    func attach(window: UIWindow, inspector: EditorInspectorSidebarViewModel, onEntitySelected: @escaping () -> Void) {
        bindWindow(window)
        attach(inspector: inspector, onEntitySelected: onEntitySelected)
    }

    private func bindWindow(_ window: UIWindow) {
        self.window = window
        hasWindow = true
        windowMode = EditorPlayWindowMode(native: window.windowManager.currentWindowMode(for: window))
        updateViewportSize(Self.viewportSize(in: window))
        #if os(macOS)
            if let fullScreenExitObserver { NotificationCenter.default.removeObserver(fullScreenExitObserver) }
            fullScreenExitObserver = NotificationCenter.default.addObserver(
                forName: .adaEngineWindowDidExitFullScreen,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.didExitFullScreen() }
            }
        #endif
    }

    func attach(inspector: EditorInspectorSidebarViewModel, onEntitySelected: (() -> Void)?) {
        self.inspector = inspector
        self.onEntitySelected = onEntitySelected
        inspector.isInspectingPlayMode = true
        inspector.runtimeSelection = inspection.selection
    }

    func attach(world: World) {
        inspection.attach(world)
    }

    func attachPlaytest(to app: AppWorlds) {
        appWorlds = app
        isReady = true
        stats.attach(to: app)
        stats.renderMetrics.recordsCameraOrder = inputMode.pickingMode != nil
        app.preparePlaytestInput = { [weak self] world in self?.applyInputGate(in: world) }
        applySimulationControls()
    }

    func setPerformanceAction(target: String?, open: ((String) -> Void)?) {
        onOpenPerformance = open
        performanceTarget = open == nil ? nil : target
    }

    func openPerformance() {
        guard let performanceTarget else {
            return
        }
        onOpenPerformance?(performanceTarget)
    }

    func setStatsPresented(_ presented: Bool) {
        stats.setPresented(presented)
        if presented {
            isCustomSizeEditorPresented = false
        } else {
            statsTrigger.focusFirstControl()
        }
    }

    func attach(
        app: AppWorlds,
        scriptPlugin: AdaScriptPlugin?,
        sources: [AdaScriptSource],
        scriptableSchemas: [AdaScriptObjectSchema],
        scriptableCatalog: AdaScriptObjectCatalog? = nil
    ) {
        appWorlds = app
        self.scriptPlugin = scriptPlugin
        self.scriptableCatalog = scriptableCatalog
        activeSources = sources
        activeScriptableSchemas = scriptableSchemas
    }

    func reloadAdaScript(_ artifact: EditorAdaScriptProjectBuildArtifact) async throws -> Bool {
        for _ in 0..<20 {
            if appWorlds != nil, scriptPlugin != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let appWorlds, let scriptPlugin else {
            throw EditorAdaScriptRuntimeError.runtimeNotReady
        }
        let sources = artifact.sources
        let context = artifact.scenePlayRuntime.buildContext
        guard context != scriptPlugin.compilationContext || sources.count != activeSources.count ||
                zip(sources, activeSources).contains(where: { $0.path != $1.path || $0.source != $1.source }) else {
            return false
        }
        guard artifact.scenePlayRuntime.schemas == activeScriptableSchemas else {
            throw AdaScriptError.invalidManifest("AdaScript scriptable-object schemas require a game restart.")
        }
        let scriptableObjects = activeScriptableSchemas.isEmpty ? nil : try AdaScriptObjectRegistration.prepareReload(
            schemas: activeScriptableSchemas,
            sources: sources,
            moduleName: artifact.moduleName,
            replacing: scriptableCatalog,
            context: context
        )
        try await scriptPlugin.reload(
            sources: sources,
            in: appWorlds,
            startupSystemIdentifier: artifact.entry.startupSystem,
            scriptableObjects: scriptableObjects,
            context: context
        )
        activeSources = sources
        return true
    }

    #if os(macOS) || os(Windows) || os(Linux)
        @ObservationIgnored private var sendSelection: ((EditorPlayInspectionModel.Snapshot?) -> Void)?
        @ObservationIgnored private var lastSelection: EditorPlayInspectionModel.Snapshot?

        func attachPlayerWindow(_ window: UIWindow, selection: @escaping (EditorPlayInspectionModel.Snapshot?) -> Void) {
            bindWindow(window)
            isSeparateProcess = true
            sendSelection = selection
            applySize()
        }
    #endif

    func refresh() {
        inspection.refresh()
        if let appWorlds {
            observeSceneReplacement(in: appWorlds.main)
            let audioAvailable = appWorlds.main.getResource(AudioServer.self) != nil
            if hasAudio != audioAvailable { hasAudio = audioAvailable }
            stats.updateScene(from: appWorlds.main)
        }
        publishSelection()
    }

    func prepareFrame(world: World, texture: Texture2D) -> @MainActor () -> Void {
        let presentPicking = picking.prepareFrame(world: world, texture: texture, mode: inputMode.pickingMode, metrics: stats.renderMetrics)
        let presentStats = stats.prepareFrame(texture)
        return {
            presentPicking()
            presentStats()
        }
    }

    private func observeSceneReplacement(in world: World) {
        guard let navigator = world.getResource(SceneNavigator.self), observedNavigator !== navigator else {
            return
        }
        observedNavigator = navigator
        navigator.onSceneWillReplace { [weak self, weak navigator] in
            // SceneNavigator runs replacement handlers before mutating the world on MainActor.
            MainActor.assumeIsolated {
                guard let self, self.observedNavigator === navigator else {
                    return
                }
                self.pendingSelection?.cancel()
                self.picking.reset()
                self.applySelection(nil)
                self.stats.resetForSceneReplacement()
            }
        }
    }

    private func publishSelection() {
        #if os(macOS) || os(Windows) || os(Linux)
            if let sendSelection, lastSelection != inspection.selection {
                lastSelection = inspection.selection
                sendSelection(lastSelection)
            }
        #endif
        if let inspector, inspector.runtimeSelection != inspection.selection {
            inspector.runtimeSelection = inspection.selection
        }
    }

    func selectEntity(_ id: Entity.ID?) {
        pendingSelection?.cancel()
        guard let app = appWorlds else {
            applySelection(id)
            return
        }
        pendingSelection = Task { [weak self, weak app] in
            guard let app else {
                return
            }
            try? await app.withWorldAccess {
                guard let self, self.appWorlds === app else {
                    return
                }
                self.applySelection(id)
            }
        }
    }

    private func applySelection(_ id: Entity.ID?) {
        inspection.select(id)
        publishSelection()
        if inspection.selection != nil { onEntitySelected?() }
    }

    func setInputMode(_ mode: EditorPlayInputMode) {
        guard inputMode != mode else {
            return
        }
        inputMode = mode
        stats.renderMetrics.recordsCameraOrder = mode.pickingMode != nil
        if mode == .input { picking.reset() }
    }

    func togglePause() {
        guard isReady else {
            return
        }
        isPaused.toggle()
        stats.setPaused(isPaused)
        applySimulationControls()
    }

    func step() {
        guard isPaused else {
            return
        }
        appWorlds?.requestPlaytestSimulationStep()
    }

    func setSpeed(_ value: Float) {
        guard Self.speeds.contains(value), speed != value else {
            return
        }
        speed = value
        applySimulationControls()
    }

    func releaseGamePointer() {
        pointerReleaseRequested = true
    }

    func toggleMute() {
        if isMuted {
            restoreVolume()
        } else if let server = appWorlds?.main.getResource(AudioServer.self) {
            savedGain = server.masterVolume
            mutedAudioServer = server
            server.masterVolume = 0
            isMuted = true
        }
    }

    private func restoreVolume() {
        if let savedGain { mutedAudioServer?.masterVolume = savedGain }
        savedGain = nil
        mutedAudioServer = nil
        isMuted = false
    }

    private func applySimulationControls() {
        appWorlds?.setPlaytestSimulation(paused: isPaused, speed: speed)
    }

    private func applyInputGate(in world: World) {
        guard world.getResource(Input.self) != nil else {
            return
        }
        let input = world.getRefResource(Input.self)
        if input.wrappedValue.isGameplayInputEnabled != inputEnabled {
            input.wrappedValue.setGameplayInputEnabled(inputEnabled)
        }
        if pointerReleaseRequested {
            pointerReleaseRequested = false
            input.wrappedValue.suspendGameplayPointerCapture()
        }
    }

    func updateViewportSize(_ size: Size) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0, size != windowSize else {
            return
        }
        windowSize = size
        guard let window else {
            return
        }
        #if os(macOS)
            guard pendingWindowMode == nil else {
                return
            }
        #endif
        let actual = EditorPlayWindowMode(native: window.windowManager.currentWindowMode(for: window))
        if windowMode != actual { windowMode = actual }
        if actual == .windowed { lastWindowedSize = size }
    }

    func setWindowMode(_ mode: EditorPlayWindowMode) {
        guard let window, EditorPlayWindowMode.supported.contains(mode) else {
            return
        }
        let actual = EditorPlayWindowMode(native: window.windowManager.currentWindowMode(for: window))
        guard mode != actual else {
            return
        }
        if actual == .windowed { lastWindowedSize = windowSize }
        windowMode = mode
        #if os(macOS)
            if actual == .fullScreen {
                pendingWindowMode = mode
                window.setWindowMode(.windowed)
                return
            }
        #endif
        window.setWindowMode(mode.native)
        if mode == .windowed { resizeWindow(window, to: lastWindowedSize) }
    }

    #if os(macOS)
        private func didExitFullScreen() {
            guard let window else {
                return
            }
            defer { pendingWindowMode = nil }
            if pendingWindowMode == .maximized {
                window.setWindowMode(.fullScreenWindowed)
                windowMode = .maximized
            } else {
                if pendingWindowMode == .windowed { resizeWindow(window, to: lastWindowedSize) }
                windowMode = EditorPlayWindowMode(native: window.windowManager.currentWindowMode(for: window))
            }
        }
    #endif

    func selectSize(_ size: EditorGameWindowSize, presentsCustomEditor: Bool = false) {
        if size == .custom, presentsCustomEditor {
            isCustomSizeEditorPresented = true
            return
        }
        selectedSize = size
        if size != .custom { applySize() }
    }

    func applySize() {
        guard let window, windowMode == .windowed,
              let size = selectedSize.size(projectSize: projectSize, customWidth: customWidth, customHeight: customHeight) else {
            return
        }
        resizeWindow(window, to: size)
    }

    func applyCustomSize() {
        guard customSizeIsValid else {
            return
        }
        selectedSize = .custom
        applySize()
        isCustomSizeEditorPresented = false
    }

    private func resizeWindow(_ window: UIWindow, to size: Size) {
        window.frame.size = Size(width: size.width, height: size.height + EditorGameWindowToolbar.height)
    }

    private static func viewportSize(in window: UIWindow) -> Size {
        Size(width: window.frame.width, height: max(1, window.frame.height - EditorGameWindowToolbar.height))
    }

    func finish() {
        pendingSelection?.cancel()
        pendingSelection = nil
        observedNavigator = nil
        stats.reset()
        stats.renderMetrics.recordsCameraOrder = false
        picking.reset()
        restoreVolume()
        inputMode = .input
        isPaused = false
        speed = 1
        pointerReleaseRequested = false
        if let app = appWorlds {
            app.resetPlaytestSimulation()
            Task { [weak self, weak app] in
                guard let app else {
                    return
                }
                try? await app.withWorldAccess {
                    guard self?.appWorlds !== app, app.main.getResource(Input.self) != nil else {
                        return
                    }
                    let input = app.main.getRefResource(Input.self)
                    input.wrappedValue.setGameplayInputEnabled(true)
                    input.wrappedValue.suspendGameplayPointerCapture()
                }
            }
        }
        appWorlds = nil
        isReady = false
        hasAudio = false
        hasWindow = false
        windowMode = .windowed
        isSeparateProcess = false
        isCustomSizeEditorPresented = false
        statsTrigger = ViewProxy()
        performanceTarget = nil
        onOpenPerformance = nil
        scriptPlugin = nil
        scriptableCatalog = nil
        activeSources = []
        activeScriptableSchemas = []
        inspector?.runtimeSelection = nil
        inspector?.isInspectingPlayMode = false
        inspection.reset()
        #if os(macOS) || os(Windows) || os(Linux)
            sendSelection = nil
            lastSelection = nil
        #endif
        #if os(macOS)
            if let fullScreenExitObserver { NotificationCenter.default.removeObserver(fullScreenExitObserver) }
            fullScreenExitObserver = nil
            pendingWindowMode = nil
        #endif
        window = nil
        inspector = nil
        onEntitySelected = nil
    }
}
