//
//  EditorSettingsWindow.swift
//  AdaEditor
//

@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import Foundation
import Observation

enum EditorSettingsSection: String, CaseIterable, Hashable, Sendable {
    case general
    case buildExport
    case achievements
    case notifications
    case project
    case agent

    var title: String {
        switch self {
        case .achievements:
            "Achievements"
        case .notifications:
            "Notifications"
        case .general:
            "General"
        case .buildExport:
            "Build & Export"
        case .project:
            "Project"
        case .agent:
            "Agent"
        }
    }

    var icon: String {
        switch self {
        case .achievements:
            "\u{EA23}"
        case .notifications:
            "\u{E7F4}"
        case .general:
            "\u{E8B8}"
        case .buildExport:
            "\u{E869}"
        case .project:
            "\u{E2C7}"
        case .agent:
            "\u{E65F}"
        }
    }
}

@Observable
@MainActor
final class EditorSettingsWindowViewModel {
    var selectedSection: EditorSettingsSection {
        didSet {
            if selectedSection != oldValue {
                selectedPage = pages(in: selectedSection).first
            }
        }
    }
    var selectedPage: String?
    #if os(macOS) || os(Windows)
    var localMCPServer: UUID?
    var localMCPToolDetails: String?
    #endif
    var collapsedSections: Set<EditorSettingsSection> = []
    private let globalAgent = EditorAgentViewModel(project: nil)
    var agent: EditorAgentViewModel { editorViewModel?.agent ?? globalAgent }
    var searchText = "" {
        didSet {
            guard !searchText.isEmpty else {
                return
            }
            for section in filteredSections { collapsedSections.remove(section) }
        }
    }
    var editorViewModel: EditorViewModel?
    var codeFontSize: Double
    var codeFontFamily: EditorCodeFontFamily
    var codeFontWeight: EditorCodeFontWeight
    var keywordFontWeight: EditorCodeFontWeight
    var codePalettePreset: EditorCodePalettePreset
    var generalSettingsStatusMessage = ""
    private static let qualityKey = "AdaStudio.sceneQuality"
    private static let targetKey = "AdaStudio.sceneTargetFPS"
    private(set) static var appliedQuality = loadQuality(from: .standard)
    var graphics: SceneViewQuality

    var showsGraphics: Bool {
        selectedSection == .general && selectedPage == EditorSettingsPage.graphics
    }

    static func loadQuality(from defaults: UserDefaults) -> SceneViewQuality {
        SceneViewQuality(
            mode: SceneViewQuality.Mode(rawValue: defaults.string(forKey: qualityKey) ?? "") ?? .auto,
            target: defaults.integer(forKey: targetKey)
        )
    }

    func applyGraphics() {
        buildExportDefaults.set(graphics.mode.rawValue, forKey: Self.qualityKey)
        buildExportDefaults.set(graphics.target, forKey: Self.targetKey)
        if buildExportDefaults === UserDefaults.standard { Self.appliedQuality = graphics }
        generalSettingsStatusMessage = "Applied to open editors"
    }
    var buildExportConfiguration: EditorBuildExportConfiguration
    let buildExportDefaults: UserDefaults
    var buildExportSettingsStatusMessage = ""
    var scanningBuildPlatforms: Set<EditorBuildPlatform> = []
    var scannedBuildPlatforms: Set<EditorBuildPlatform> = []
    @ObservationIgnored let buildToolDiscovery = EditorBuildToolDiscovery()
    var inputBindingsDraft: EditorInputBindingsDraft
    var adaScriptContracts: AdaScriptContractMode
    var adaScriptTypeChecking: AdaScriptTypeCheckingMode
    var runtimeDraft: EditorRuntimeSettingsDraft
    var runtimeSettings: AdaProjectRuntime
    var runtimeSettingsStatusMessage = ""
    #if os(Windows) && arch(x86_64)
    var nativeExtensionReview: EditorNativeExtensionReview?
    #endif
    private(set) var steamworksSDKFolder: URL?
    private var steamworksSDKError: String?
    var buildSystemDraft: String

    init(
        editorViewModel: EditorViewModel?,
        selectedSection: EditorSettingsSection,
        selectedPage: String? = nil,
        buildExportDefaults: UserDefaults = .standard
    ) {
        let runtimeSettings = Self.loadRuntimeSettings(from: editorViewModel)
        self.editorViewModel = editorViewModel
        self.buildExportDefaults = buildExportDefaults
        self.graphics = Self.loadQuality(from: buildExportDefaults)
        self.buildExportConfiguration = .load(defaults: buildExportDefaults)
        self.selectedSection = selectedSection
        self.codeFontSize = editorViewModel?.workbench.codeFontSize ?? 14
        self.codeFontFamily = editorViewModel?.workbench.codeFontFamily ?? .firaCode
        self.codeFontWeight = editorViewModel?.workbench.codeFontWeight ?? .medium
        self.keywordFontWeight = editorViewModel?.workbench.keywordFontWeight ?? .bold
        self.codePalettePreset = EditorCodePalettePreset.matching(editorViewModel?.workbench.codeColorPalette ?? .godot)
        self.inputBindingsDraft = Self.loadInputBindings(from: editorViewModel)
        self.adaScriptContracts = Self.loadContracts(from: editorViewModel)
        self.adaScriptTypeChecking = Self.loadTypeChecking(from: editorViewModel)
        self.runtimeSettings = runtimeSettings
        self.runtimeDraft = EditorRuntimeSettingsDraft(runtime: runtimeSettings)
        self.buildSystemDraft = editorViewModel?.projectBuildSystem?.rawValue ?? AdaProjectBuildSystem.adaScript.rawValue
        self.selectedPage = nil
        loadSteamworksSDKPreference()
        let availablePages = pages(in: selectedSection)
        self.selectedPage = selectedPage.flatMap { availablePages.contains($0) ? $0 : nil } ?? availablePages.first
    }

    var searchTextBinding: Binding<String> {
        Binding(get: { self.searchText }, set: { self.searchText = $0 })
    }

    var filteredSections: [EditorSettingsSection] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return EditorSettingsSection.allCases
        }
        return EditorSettingsSection.allCases.filter { $0.title.localizedCaseInsensitiveContains(query) || !visiblePages(in: $0).isEmpty }
    }

    var projectName: String {
        editorViewModel?.project?.name ?? "No Project"
    }

    var usesGlobalAgentSettings: Bool {
        selectedSection == .agent && !showsPage(EditorSettingsPage.imageGeneration)
    }

    var scopeTitle: String {
        if showsGraphics { return L10n.text("All Projects") }
        if selectedSection == .buildExport {
            return L10n.text("This Computer")
        }
        return usesGlobalAgentSettings ? L10n.text("All Projects") : projectName
    }

    func update(
        editorViewModel: EditorViewModel?,
        selectedSection: EditorSettingsSection,
        selectedPage: String? = nil
    ) {
        #if os(Windows) && arch(x86_64)
        nativeExtensionReview = nil
        #endif
        self.editorViewModel = editorViewModel
        self.selectedSection = selectedSection
        let availablePages = pages(in: selectedSection)
        graphics = Self.loadQuality(from: buildExportDefaults)
        self.selectedPage = selectedPage.flatMap { availablePages.contains($0) ? $0 : nil } ?? availablePages.first
        if let workbench = editorViewModel?.workbench {
            codeFontSize = workbench.codeFontSize
            codeFontFamily = workbench.codeFontFamily
            codeFontWeight = workbench.codeFontWeight
            keywordFontWeight = workbench.keywordFontWeight
            codePalettePreset = EditorCodePalettePreset.matching(workbench.codeColorPalette)
        }
        inputBindingsDraft = Self.loadInputBindings(from: editorViewModel)
        adaScriptContracts = Self.loadContracts(from: editorViewModel)
        adaScriptTypeChecking = Self.loadTypeChecking(from: editorViewModel)
        runtimeSettings = Self.loadRuntimeSettings(from: editorViewModel)
        runtimeDraft = EditorRuntimeSettingsDraft(runtime: runtimeSettings)
        loadSteamworksSDKPreference()
        buildSystemDraft = editorViewModel?.projectBuildSystem?.rawValue ?? AdaProjectBuildSystem.adaScript.rawValue
        editorViewModel?.projectBuildSystemError = nil
        generalSettingsStatusMessage = ""
        runtimeSettingsStatusMessage = ""
    }

    func selectCodeFontFamily(_ family: EditorCodeFontFamily) {
        codeFontFamily = family
        generalSettingsStatusMessage = ""
    }

    func increaseCodeFontSize() {
        codeFontSize = min(codeFontSize + 1, 28)
        generalSettingsStatusMessage = ""
    }

    func decreaseCodeFontSize() {
        codeFontSize = max(codeFontSize - 1, 8)
        generalSettingsStatusMessage = ""
    }

    func resetCodeFontSize() {
        codeFontSize = 14
        generalSettingsStatusMessage = ""
    }

    func selectCodeFontWeight(_ weight: EditorCodeFontWeight) {
        codeFontWeight = weight
        generalSettingsStatusMessage = ""
    }

    func selectKeywordFontWeight(_ weight: EditorCodeFontWeight) {
        keywordFontWeight = weight
        generalSettingsStatusMessage = ""
    }

    func selectCodePalette(_ preset: EditorCodePalettePreset) {
        codePalettePreset = preset
        generalSettingsStatusMessage = ""
    }

    func applyGeneralSettings() {
        guard let workbench = editorViewModel?.workbench else {
            return
        }
        workbench.codeFontSize = codeFontSize
        workbench.codeFontFamily = codeFontFamily
        workbench.codeFontWeight = codeFontWeight
        workbench.keywordFontWeight = keywordFontWeight
        workbench.codeColorPalette = codePalettePreset.palette
        generalSettingsStatusMessage = "Applied to open editors"
    }

    var isAdaScriptProject: Bool {
        editorViewModel?.projectBuildSystem?.isAdaScript == true
    }

    var buildSystemBinding: Binding<String> {
        Binding(get: { self.buildSystemDraft }, set: { value in
            self.buildSystemDraft = value
            self.editorViewModel?.projectBuildSystemError = nil
            self.runtimeSettingsStatusMessage = ""
        })
    }

    func runtimeTextBinding(_ keyPath: WritableKeyPath<EditorRuntimeSettingsDraft, String>) -> Binding<String> {
        Binding(
            get: { self.runtimeDraft[keyPath: keyPath] },
            set: {
                self.runtimeDraft[keyPath: keyPath] = $0
                self.runtimeSettingsStatusMessage = ""
            }
        )
    }

    var hasLegacySteamworksAddon: Bool { editorViewModel?.studioTools.steamworksAddon != nil }
    var hasSteamworksAddon: Bool { hasLegacySteamworksAddon || editorViewModel?.studioTools.nativeSteamworksAddonInstalled == true }

    var steamworksEnabledBinding: Binding<Bool> {
        Binding(get: { self.runtimeDraft.steamworksEnabled }, set: {
            self.runtimeDraft.steamworksEnabled = $0
            self.runtimeSettingsStatusMessage = ""
        })
    }

    var steamworksSetupStatus: String {
        if let steamworksSDKError {
            return steamworksSDKError
        }
        guard EditorRuntimeSettingsDraft.parseSteamworksAppID(runtimeDraft.steamworksAppID) != nil else {
            return "Enter a Steam App ID in the Steamworks runtime settings."
        }
        return "Steamworks SDK is ready for Windows x64."
    }

    var steamworksSetupReady: Bool {
        steamworksSDKError == nil && EditorRuntimeSettingsDraft.parseSteamworksAppID(runtimeDraft.steamworksAppID) != nil
    }

    func selectSteamworksSDK() async {
        guard let project = editorViewModel?.projectURL,
              let folder = await EditorStudioPluginPicker.pickFolder(title: "Choose Steamworks SDK Folder"),
              editorViewModel?.projectURL == project, hasSteamworksAddon else { return }
        do {
            _ = try EditorSteamworksAddon.sdkLibrary(at: folder)
            try EditorSteamworksAddon.rememberSDKFolder(folder, in: project, defaults: buildExportDefaults)
            steamworksSDKFolder = EditorSteamworksAddon.sdkFolder(in: project, defaults: buildExportDefaults)
            steamworksSDKError = nil
        } catch { steamworksSDKError = error.localizedDescription }
    }

    func refreshSteamworksSettings() {
        let saved = Self.loadRuntimeSettings(from: editorViewModel).plugins.settings.steamworks
        runtimeDraft.steamworksAppID = saved.appID.map(String.init) ?? ""
        runtimeDraft.steamworksEnabled = saved.enabled
        loadSteamworksSDKPreference()
    }

    private func loadSteamworksSDKPreference() {
        steamworksSDKFolder = nil
        steamworksSDKError = nil
        guard EditorSteamworksAddon.isSupported, let project = editorViewModel?.projectURL else {
            return
        }
        steamworksSDKFolder = EditorSteamworksAddon.sdkFolder(in: project, defaults: buildExportDefaults)
        guard let steamworksSDKFolder else {
            steamworksSDKError = EditorSteamworksAddon.Failure.missingSDK.localizedDescription
            return
        }
        do {
            _ = try EditorSteamworksAddon.sdkLibrary(at: steamworksSDKFolder)
        } catch {
            steamworksSDKError = error.localizedDescription
        }
    }

    func selectRuntimePreset(_ preset: AdaProjectRuntimePluginPreset) {
        var plugins = runtimeSettings.plugins
        plugins.preset = preset
        plugins.enable = []
        plugins.disable = []
        do {
            _ = try EditorAdaScriptRuntimePluginResolver.resolve(plugins)
            runtimeSettings.plugins = plugins
            runtimeSettingsStatusMessage = ""
        } catch {
            runtimeSettingsStatusMessage = error.localizedDescription
        }
    }

    func selectTypeChecking(_ mode: AdaScriptTypeCheckingMode) {
        adaScriptTypeChecking = mode
        runtimeSettingsStatusMessage = ""
    }

    func isRuntimePluginEnabled(_ pluginID: AdaProjectRuntimePluginID) -> Bool {
        (try? EditorAdaScriptRuntimePluginResolver.resolve(runtimeSettings.plugins))?.contains(pluginID) == true
    }

    func toggleRuntimePlugin(_ pluginID: AdaProjectRuntimePluginID) {
        var plugins = runtimeSettings.plugins
        if isRuntimePluginEnabled(pluginID) {
            plugins.enable.removeAll { $0 == pluginID }
            if !plugins.disable.contains(pluginID) {
                plugins.disable.append(pluginID)
            }
        } else {
            plugins.disable.removeAll { $0 == pluginID }
            if !plugins.enable.contains(pluginID) {
                plugins.enable.append(pluginID)
            }
        }
        plugins.enable.sort { $0.rawValue < $1.rawValue }
        plugins.disable.sort { $0.rawValue < $1.rawValue }
        do {
            _ = try EditorAdaScriptRuntimePluginResolver.resolve(plugins)
            runtimeSettings.plugins = plugins
            runtimeSettingsStatusMessage = ""
        } catch {
            runtimeSettingsStatusMessage = error.localizedDescription
        }
    }

    func selectUpscaling(_ upscaling: AdaProjectRenderingSettings.Upscaling?) {
        runtimeDraft.upscaling = upscaling
        runtimeSettingsStatusMessage = ""
    }

    /// The runtime composition that would be saved for this host platform, as persisted in `.ada/runtime-manifest.json`.
    var resolvedRuntimeManifestText: String {
        do {
            let runtime = try runtimeDraft.applying(to: runtimeSettings)
            let resolved = try EditorAdaScriptRuntimePluginResolver.resolve(runtime.plugins)
            let data = try EditorAdaScriptResolvedRuntimeManifest(project: runtime, resolved: resolved).encoded()
            return String(bytes: data, encoding: .utf8) ?? ""
        } catch {
            return error.localizedDescription
        }
    }

    func toggleRuntimeWindowResizable() {
        runtimeDraft.windowIsResizable.toggle()
        runtimeSettingsStatusMessage = ""
    }

    func saveProjectSettings() {
        guard let editorViewModel, !editorViewModel.isChangingProjectBuildSystem else {
            return
        }
        do {
            let buildSystem = EditorDistribution.current.supportsSwiftProjects ? AdaProjectBuildSystem(rawValue: buildSystemDraft) : nil
            let changesBuildSystem = buildSystem.map { $0 != editorViewModel.projectBuildSystem } ?? false
            let actions = try inputBindingsDraft.validatedActions()
            if isAdaScriptProject {
                runtimeSettings = try runtimeDraft.applying(to: runtimeSettings)
                _ = try EditorAdaScriptRuntimePluginResolver.resolve(runtimeSettings.plugins)
                editorViewModel.saveProjectSettings(
                    runtime: runtimeSettings,
                    inputActions: actions,
                    adaScriptTypeChecking: adaScriptTypeChecking,
                    adaScriptContracts: adaScriptContracts,
                    buildSystem: buildSystem
                )
                editorViewModel.studioTools.reloadSteamworksAddon()
            } else {
                editorViewModel.saveProjectSettings(inputActions: actions, buildSystem: buildSystem)
            }
            runtimeSettingsStatusMessage = changesBuildSystem ? "" : editorViewModel.projectSettingsStatusMessage
        } catch {
            runtimeSettingsStatusMessage = error.localizedDescription
        }
    }

    private static func loadInputBindings(from editorViewModel: EditorViewModel?) -> EditorInputBindingsDraft {
        let actions = editorViewModel?.projectURL.flatMap { try? ProjectSystem.loadProject(at: $0).inputActions } ?? []
        return EditorInputBindingsDraft(actions: actions)
    }

    private static func loadRuntimeSettings(from editorViewModel: EditorViewModel?) -> AdaProjectRuntime {
        guard
            let projectURL = editorViewModel?.projectURL,
            let project = try? ProjectSystem.loadProject(at: projectURL)
        else {
            return AdaProjectRuntime()
        }
        return project.runtime
    }

    private static func loadContracts(from editor: EditorViewModel?) -> AdaScriptContractMode {
        guard let url = editor?.projectURL else {
            return .auto
        }
        return (try? ProjectSystem.loadProject(at: url).build.adaScriptContracts) ?? .auto
    }

    private static func loadTypeChecking(from editorViewModel: EditorViewModel?) -> AdaScriptTypeCheckingMode {
        guard
            let projectURL = editorViewModel?.projectURL,
            let project = try? ProjectSystem.loadProject(at: projectURL)
        else {
            return .dynamic
        }
        return project.build.adaScriptTypeChecking
    }
}

@MainActor
enum EditorSettingsWindowController {
    static let windowTitle = "AdaEditor Settings"
    static let windowWidth: Float = 980
    static let windowHeight: Float = 680
    #if os(Windows)
        static let titleBarDragRegionHeight: Float = 32
        static let reservesSystemSafeArea = false
    #else
        static let titleBarDragRegionHeight: Float = 52
        static let reservesSystemSafeArea = true
    #endif

    static var windowConfiguration: UIWindow.Configuration {
        UIWindow.Configuration(
            title: windowTitle,
            frame: Rect(x: 0, y: 0, width: windowWidth, height: windowHeight),
            minimumSize: Size(width: 760, height: 520),
            mode: .windowed,
            chrome: .standard,
            titleBar: .init(
                background: .transparent,
                reservesSafeArea: reservesSystemSafeArea,
                dragRegionHeight: titleBarDragRegionHeight
            ),
            background: .opaque(EditorThemeColors.dark.background),
            showsImmediately: false,
            makeKey: true,
            hasShadow: true,
            isResizable: true
        )
    }

    #if os(macOS) || os(Windows) || os(Linux)
        private static weak var settingsWindow: UIWindow?
        private static var settingsViewModel: EditorSettingsWindowViewModel?

        static func open(
            editorViewModel: EditorViewModel? = nil,
            project: EditorProjectReference? = nil,
            selectedSection: EditorSettingsSection = .general,
            selectedPage: String? = nil
        ) {
            guard let windowManager = UIWindowManager.shared else {
                return
            }

            let resolvedEditorViewModel: EditorViewModel?
            if let editorViewModel {
                resolvedEditorViewModel = editorViewModel
            } else if let project,
                let existingEditorViewModel = settingsViewModel?.editorViewModel,
                existingEditorViewModel.project?.path == project.path {
                resolvedEditorViewModel = existingEditorViewModel
            } else {
                resolvedEditorViewModel = project.map { EditorViewModel(project: $0) }
            }

            if let settingsWindow,
                windowManager.windows[settingsWindow.id] != nil,
                let settingsViewModel {
                settingsViewModel.update(
                    editorViewModel: resolvedEditorViewModel,
                    selectedSection: selectedSection,
                    selectedPage: selectedPage
                )
                settingsWindow.showWindow(makeFocused: true)
                return
            }

            let viewModel = EditorSettingsWindowViewModel(
                editorViewModel: resolvedEditorViewModel,
                selectedSection: selectedSection,
                selectedPage: selectedPage
            )
            let window = windowManager.spawnWindow(configuration: windowConfiguration) {
                EditorSettingsWindowView(viewModel: viewModel, showsWindowTitleBar: true)
                    .theme(.adaEditor)
            }
            settingsViewModel = viewModel
            settingsWindow = window
            window.showWindow(makeFocused: true)
        }
    #endif
}

struct EditorSettingsWindowView: View {
    static let accessibilityIdentifier = "AdaEditor.Settings.Window"
    static let closeAccessibilityIdentifier = "AdaEditor.Settings.Close"
    static let sidebarContextAccessibilityIdentifier = "AdaEditor.Settings.SidebarContext"

    let viewModel: EditorSettingsWindowViewModel
    let showsCloseButton: Bool
    let showsWindowTitleBar: Bool

    @Environment(\.theme) var theme
    @Environment(\.dismiss) private var dismiss

    init(
        viewModel: EditorSettingsWindowViewModel,
        showsCloseButton: Bool = false,
        showsWindowTitleBar: Bool = false
    ) {
        self.viewModel = viewModel
        self.showsCloseButton = showsCloseButton
        self.showsWindowTitleBar = showsWindowTitleBar
    }

    var body: some View {
        VStack(spacing: 0) {
            #if os(Windows)
                if showsWindowTitleBar {
                    HStack(spacing: 0) {
                        Text(L10n.text("Settings"))
                            .font(.system(size: 12))
                            .padding(.horizontal, 12)
                        Spacer(minLength: 0)
                        WindowCaptionControls()
                    }
                    .frame(height: EditorSettingsWindowController.titleBarDragRegionHeight)
                    .background(theme.editorColors.surface)
                    .accessibilityIdentifier("AdaEditor.Settings.TitleBar")
                }
            #endif
            HStack(spacing: 0) {
                sidebar
                theme.editorColors.border
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)
                content
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(theme.editorColors.background)
        .foregroundColor(theme.editorColors.text)
        .accessibilityIdentifier(Self.accessibilityIdentifier)
        .modifier(EditorStudioToolPermissionPresentation(host: viewModel.editorViewModel?.studioTools, presentation: .settings))
        #if os(Windows) && arch(x86_64)
        .fullScreenCover(isPresented: Binding(
            get: { viewModel.nativeExtensionReview != nil },
            set: { if !$0 { viewModel.nativeExtensionReview = nil } }
        )) {
            if let review = viewModel.nativeExtensionReview {
                EditorNativeExtensionReviewDialog(review: review) { viewModel.nativeExtensionReview = nil }
            }
        }
        #endif
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.text("Settings"))
                .font(.system(size: 20))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 14)

            HStack(spacing: 8) {
                Text("\u{E8B6}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                    .foregroundColor(theme.editorColors.muted)
                TextField(L10n.text("Search settings…"), text: viewModel.searchTextBinding)
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.text)
                    .textFieldStyle(PlainTextFieldStyle())
                    .accessibilityIdentifier("AdaEditor.Settings.Search")
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                RoundedRectangleShape(cornerRadius: 7)
                    .fill(theme.editorColors.background)
            )
            .overlay {
                RoundedRectangleShape(cornerRadius: 7)
                    .stroke(theme.editorColors.border, lineWidth: 1)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            GeometryReader { geometry in
                ScrollView(.vertical, showsIndicators: true) {
                    EditorSettingsTree(viewModel: viewModel)
                        .frame(width: geometry.size.width, alignment: .topLeading)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.showsGraphics || viewModel.usesGlobalAgentSettings || viewModel.selectedSection == .buildExport ? L10n.text("APPLIES TO") : L10n.text("CURRENT PROJECT"))
                    .font(.system(size: 9))
                    .foregroundColor(theme.editorColors.muted)
                Text(viewModel.scopeTitle)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
            }
            .padding(16)
            .accessibilityIdentifier(Self.sidebarContextAccessibilityIdentifier)
        }
        .frame(width: 216)
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.editorColors.surface)
    }

    private var content: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                settingsScroll
                    .id("\(viewModel.selectedSection.rawValue).\(viewModel.selectedPage ?? "overview")")

                if (viewModel.showsGraphics || viewModel.editorViewModel != nil || viewModel.selectedSection == .buildExport || showsACPConnection),
                   viewModel.selectedSection != .achievements,
                   viewModel.selectedPage != EditorSettingsPage.movieMaker,
                   !viewModel.showsPage(EditorSettingsPage.studioTools), !viewModel.showsPage(EditorSettingsPage.localMCP) {
                    if !viewModel.showsPage(EditorSettingsPage.imageGeneration) {
                        settingsFooter
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .background(theme.editorColors.background)
            .navigationTitle(viewModel.selectedPage.map(EditorSettingsPage.title) ?? L10n.tr(viewModel.selectedSection.title))
            .navigationTitleFont(AdaEditorTitleFont.font(size: 22))
            .navigationTitlePosition(.leading)
            .navigationBarColor(theme.editorColors.background)
            .navigationBarTrailingItems {
                navigationBarTrailingContent
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(theme.editorColors.background)
    }

    private var showsACPConnection: Bool {
        viewModel.selectedSection == .agent && viewModel.showsPage("ACP CONNECTION")
    }

    @ViewBuilder
    private var settingsScroll: some View {
        if showsACPConnection {
            GeometryReader { geometry in
                ScrollView(.vertical, showsIndicators: true) {
                    acpConnectionSettings(viewModel.agent, width: geometry.size.width)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        .frame(width: geometry.size.width, alignment: .topLeading)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            }
        } else {
            ScrollView(.vertical) {
                selectedSectionContent
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var navigationBarTrailingContent: some View {
        HStack(spacing: 8) {
            #if os(macOS)
                if viewModel.selectedSection == .agent, viewModel.showsPage("AGENTS") {
                    EditorAgentCatalogToolbar(agent: viewModel.agent)
                }
            #endif
            Text(viewModel.scopeTitle)
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    RoundedRectangleShape(cornerRadius: 5)
                        .fill(theme.editorColors.surface)
                )
            if showsCloseButton {
                Button(L10n.text("Close")) {
                    dismiss()
                }
                .font(.system(size: 11))
                .accessibilityIdentifier(Self.closeAccessibilityIdentifier)
            }
        }
    }

    @ViewBuilder
    private var selectedSectionContent: some View {
        if viewModel.showsGraphics {
            EditorGraphicsSettings(model: viewModel)
        } else if viewModel.selectedSection == .buildExport {
            if let platform = viewModel.selectedPage.flatMap(EditorBuildPlatform.init(rawValue:)) {
                EditorBuildExportSettingsView(model: viewModel, platform: platform)
            }
        } else if viewModel.selectedSection == .achievements {
            EditorAchievementSettings()
        } else if viewModel.selectedSection == .notifications {
            EditorNotificationSettings()
        } else if viewModel.selectedSection == .agent {
            agentSettings(viewModel.agent)
        } else if viewModel.selectedSection == .general, viewModel.editorViewModel == nil {
            VStack(alignment: .leading, spacing: 0) {
                settingsGroup(EditorSettingsPage.language) { EditorLanguageSettings() }
                settingsGroup("ADA CLOUD") { EditorCloudSettingsView() }
                settingsGroup("APPEARANCE") { appearanceSettings }
                settingsGroup(EditorSettingsPage.editorDisplay) { EditorCodeDisplaySettings() }
            }
        } else if let editorViewModel = viewModel.editorViewModel {
            switch viewModel.selectedSection {
            case .achievements:
                EditorAchievementSettings()
            case .notifications:
                EditorNotificationSettings()
            case .general:
                generalSettings
            case .buildExport:
                EmptyView()
            case .project:
                projectSettings(editorViewModel)
            case .agent:
                agentSettings(viewModel.agent)
            }
        } else {
            emptyProjectSettings
        }
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsGroup(EditorSettingsPage.language) { EditorLanguageSettings() }
            settingsGroup("ADA CLOUD") { EditorCloudSettingsView() }
            settingsGroup("APPEARANCE") { appearanceSettings }
            settingsGroup(EditorSettingsPage.editorDisplay) {
                EditorCodeDisplaySettings()
            }
            settingsGroup("EDITOR FONT") {
                settingsRow(
                    title: "Font Family",
                    detail: "Typeface used by source and scene editors."
                ) {
                    HStack(spacing: 6) {
                        ForEach(EditorCodeFontFamily.allCases, id: \.self) { family in
                            selectionButton(family.title, selected: viewModel.codeFontFamily == family) {
                                viewModel.selectCodeFontFamily(family)
                            }
                        }
                    }
                }
                settingsRow(
                    title: "Base Weight",
                    detail: "Default weight for code text."
                ) {
                    HStack(spacing: 6) {
                        ForEach(EditorCodeFontWeight.allCases, id: \.self) { weight in
                            selectionButton(weight.title, selected: viewModel.codeFontWeight == weight) {
                                viewModel.selectCodeFontWeight(weight)
                            }
                        }
                    }
                }
                settingsRow(
                    title: "Code Font Size",
                    detail: "Controls the font size used by source editors."
                ) {
                    HStack(spacing: 6) {
                        compactButton("−", action: viewModel.decreaseCodeFontSize)
                        Text(L10n.text("\(Int(viewModel.codeFontSize)) pt"))
                            .font(.system(size: 11))
                            .foregroundColor(theme.editorColors.text)
                            .frame(width: 48)
                        compactButton("+", action: viewModel.increaseCodeFontSize)
                        compactButton("Reset", action: viewModel.resetCodeFontSize)
                    }
                }
            }
            settingsGroup("SYNTAX APPEARANCE") {
                settingsRow(
                    title: "Color Palette",
                    detail: "Colors used for syntax categories."
                ) {
                    HStack(spacing: 6) {
                        ForEach(EditorCodePalettePreset.allCases, id: \.self) { preset in
                            paletteButton(preset)
                        }
                    }
                }
                settingsRow(
                    title: "Keyword Font",
                    detail: "Emphasize language keywords and annotations."
                ) {
                    HStack(spacing: 6) {
                        ForEach(EditorCodeFontWeight.allCases, id: \.self) { weight in
                            selectionButton(weight.title, selected: viewModel.keywordFontWeight == weight) {
                                viewModel.selectKeywordFontWeight(weight)
                            }
                        }
                    }
                }
                codeAppearancePreview
            }
        }
    }

    private var appearanceSettings: some View {
        VStack(alignment: .leading, spacing: 4) {
            if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                EditorSidebarIconSettings()
                EditorTreeSizeSettings()
            }
            EditorAgentGlowSettings()
        }
    }

    private func projectSettings(_ editorViewModel: EditorViewModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsGroup(EditorSettingsPage.movieMaker) {
                EditorMovieProfileSettingsView(viewModel: editorViewModel)
            }
            settingsGroup(EditorSettingsPage.studioTools) {
                EditorStudioToolsSettings(
                    host: editorViewModel.studioTools,
                    configureSteamworks: viewModel.isAdaScriptProject ? {
                        viewModel.selectPage(EditorSettingsPage.steamworks, in: .project)
                    } : nil
                )
            }
            settingsGroup("PROJECT") {
                if EditorDistribution.current.supportsSwiftProjects {
                    settingsRow(title: "Build System", detail: "Applies to every build target.") {
                        EditorEnumField(
                            cases: [AdaProjectBuildSystem.adaScript.rawValue, AdaProjectBuildSystem.swiftpm.rawValue],
                            selection: viewModel.buildSystemBinding,
                            accessibilityID: "AdaEditor.Settings.BuildSystem",
                            labels: ["adascript": "AdaScript", "swiftpm": "SwiftPM"],
                            localizesValues: false
                        )
                        .frame(width: 168)
                        .disabled(!editorViewModel.canChangeBuildTarget)
                    }
                    if let error = editorViewModel.projectBuildSystemError {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundColor(.red)
                            .accessibilityIdentifier("AdaEditor.Settings.BuildSystem.Error")
                    }
                }
                settingsField(
                    editorViewModel.project?.name ?? "Game",
                    detail: "Display name used by the project and runtime window.",
                    text: editorViewModel.projectDisplayNameBinding
                )
                settingsField(
                    "com.example.game",
                    detail: "Bundle identifier used by packaged applications.",
                    text: editorViewModel.projectBundleIdentifierBinding
                )
                settingsField(
                    "Assets/Scenes/Main.ascn",
                    detail: viewModel.isAdaScriptProject
                        ? "Main scene loaded when the game starts and used by Play Mode."
                        : "Fallback for editor Play Mode; Swift games choose their scene in App code.",
                    text: editorViewModel.projectMainSceneBinding
                )
            }
            if viewModel.isAdaScriptProject {
                EditorRuntimeProjectSettingsView(
                    projectName: editorViewModel.project?.name ?? "Game",
                    viewModel: viewModel
                )
            }
            #if os(Windows) || os(macOS)
            if EditorDistribution.current.supportsSwiftProjects, viewModel.showsPage(EditorSettingsPage.openXR) {
                EditorOpenXRSettings(model: editorViewModel)
                    .accessibilityIdentifier("AdaEditor.Settings.Group." + EditorSettingsPage.openXR)
            }
            #endif
            if viewModel.showsPage("INPUT BINDINGS") {
                EditorInputBindingsSettings(draft: viewModel.inputBindingsDraft)
            }
            settingsGroup("RESOURCE ROOTS") {
                settingsField(
                    "Assets, Localization",
                    detail: "Comma or newline separated project-relative folders.",
                    text: editorViewModel.projectResourceRootsBinding
                )
            }
            settingsGroup("BUILD FILE SELECTION") {
                EditorBuildFileList(viewModel: editorViewModel, selection: .included)
                EditorBuildFileList(viewModel: editorViewModel, selection: .excluded)
            }
            settingsGroup("RUN DESTINATION") {
                HStack(spacing: 8) {
                    ForEach(EditorRunDestination.toolbarDestinations, id: \.self) { destination in
                        selectionButton(destination.rawValue, selected: editorViewModel.selectedRunDestination == destination) {
                            editorViewModel.selectRunDestination(destination)
                        }
                    }
                }
            }
            if !viewModel.isAdaScriptProject {
                settingsGroup("LAUNCH") {
                    settingsField(
                        "--debug",
                        detail: "Arguments passed to the Swift executable, one per line.",
                        text: editorViewModel.projectRunArgumentsBinding
                    )
                }
            }
        }
    }

    private func agentSettings(_ agent: EditorAgentViewModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if viewModel.showsPage("AGENTS") {
                EditorSloppyInviteSettingsView(catalog: agent.catalog)
                    .padding(.bottom, 20)
                EditorAgentCatalogView(agent: agent, showsToolbar: false)
            }
            #if os(macOS) || os(Windows)
            if viewModel.showsPage(EditorSettingsPage.localMCP) {
                localMCPSettings(EditorLocalMCPSettings.shared)
            }
            #endif
            #if os(Windows)
            settingsGroup(EditorSettingsPage.blenderMCP) {
                blenderMCPSettings(EditorBlenderMCPSettings.shared)
            }
            #endif
            #if os(macOS) || os(Windows) || os(Linux)
                if viewModel.showsPage(EditorSettingsPage.imageGeneration), let projectURL = agent.projectURL {
                    EditorDesktopImageProviderSettings(projectURL: projectURL, agent: agent)
                        .id(projectURL)
                }
            #endif
            settingsGroup("PERMISSIONS") {
                HStack(spacing: 8) {
                    selectionButton("Allow once", selected: agent.agentPermissionMode == .allowOnce) {
                        agent.selectPermissionMode(.allowOnce)
                    }
                    selectionButton("Deny", selected: agent.agentPermissionMode == .deny) {
                        agent.selectPermissionMode(.deny)
                    }
                }
                Text(L10n.text("File access is restricted to the project root. Terminal working directories are validated against it."))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(2)
            }
            settingsGroup("CONTEXT") {
                EditorAgentSkillDirectoriesView(agent: agent)
                Text(L10n.text("Live scene, entity, asset, render and UI inspection is provided through the embedded AdaEditor Runtime MCP server."))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(3)
            }
        }
    }

    private func acpConnectionSettings(
        _ agent: EditorAgentViewModel,
        width: Float
    ) -> some View {
        settingsGroup("ACP CONNECTION") {
            Text(L10n.text("Configure the agent used by all projects in AdaEditor."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            selectionButton(
                agent.agentEnabled ? "Enabled" : "Disabled",
                selected: agent.agentEnabled,
                action: agent.toggleAgentEnabled
            )
            settingsInput("Agent executable, e.g. codex-acp", text: agent.agentCommandBinding)
            EditorAgentConnectionList(agent: agent, kind: .arguments, compact: width < 570, stacksHeader: width < 320)
            settingsInput("Working directory (relative to each project)", text: agent.agentWorkingDirectoryBinding)
            EditorAgentConnectionList(agent: agent, kind: .environment, compact: width < 570, stacksHeader: width < 320)
        }
    }

    #if os(Windows)
    private func blenderMCPSettings(_ blender: EditorBlenderMCPSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.text("Connect only a Blender MCP executable you trust. It runs with your Windows account's permissions."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            Text(L10n.text("Blender MCP executable"))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.text)
            settingsInput("Path to mcp-for-blender.exe", text: Binding(get: { blender.executablePath }, set: { blender.executablePath = $0 }))
                .disabled(blender.connected || blender.connecting)
                .accessibilityIdentifier("AdaEditor.Settings.BlenderMCP.Executable")
            HStack(spacing: 8) {
                if blender.connected || blender.connecting {
                    compactButton(blender.connecting ? "Cancel" : "Disconnect") { Task { await blender.disconnect() } }
                } else {
                    compactButton("Connect") { Task { await blender.connect() } }
                        .disabled(blender.executablePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text(L10n.tr(blender.connecting ? "Connecting to Blender MCP…" : blender.connected ? "Blender MCP connected" : "Blender MCP disconnected"))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
            }
            if let message = blender.errorMessage {
                Text(L10n.tr(message)).font(.system(size: 12)).foregroundColor(theme.editorColors.text)
            }
            Toggle(L10n.text("Allow Ada AI to create and export GLB models"), isOn: Binding(get: { blender.isEnabled }, set: { blender.enable($0) }))
                .disabled(!blender.connected)
                .accessibilityIdentifier("AdaEditor.Settings.BlenderMCP.Export")
        }
    }
    #endif

    private var emptyProjectSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("Open or select a project to edit its settings."))
                .font(.system(size: 14))
                .foregroundColor(theme.editorColors.text)
            Text(L10n.text("General editor preferences will become available in an editor window."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
        }
        .padding(18)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangleShape(cornerRadius: 8)
                .fill(theme.editorColors.surfaceElevated)
        )
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        if viewModel.showsPage(title) {
            VStack(alignment: .leading, spacing: 10) {
                Text(EditorSettingsPage.title(title))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.blue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("AdaEditor.Settings.Group.\(title)")
                Divider()
                content()
            }
        }
    }

    private func settingsRow<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder control: @escaping () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr(title))
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(3)
                Text(L10n.tr(detail))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(3)
            }
            Spacer()
            control()
        }
        .padding(.vertical, 8)
    }

    private func settingsField(_ placeholder: String, detail: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr(detail))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            settingsInput(placeholder, text: text)
        }
    }

    func settingsInput(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(L10n.tr(placeholder), text: text)
            .font(.system(size: 12))
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 10)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34, maxHeight: 34)
            .background(
                RoundedRectangleShape(cornerRadius: 6)
                    .fill(theme.editorColors.surface)
            )
            .overlay {
                RoundedRectangleShape(cornerRadius: 6)
                    .stroke(theme.editorColors.border, lineWidth: 1)
            }
            .textFieldStyle(PlainTextFieldStyle())
    }

    func selectionButton(_ title: String, selected: Bool, localizesTitle: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(localizesTitle ? L10n.tr(title) : title)
                .font(.system(size: 11))
                .foregroundColor(selected ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    RoundedRectangleShape(cornerRadius: 6)
                        .fill(selected ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.surface)
                )
        }
        .buttonStyle(DefaultButtonStyle())
    }

    func compactButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(
                    RoundedRectangleShape(cornerRadius: 5)
                        .fill(theme.editorColors.surface)
                )
        }
        .buttonStyle(DefaultButtonStyle())
    }

    private func paletteButton(_ preset: EditorCodePalettePreset) -> some View {
        let isSelected = viewModel.codePalettePreset == preset
        return Button {
            viewModel.selectCodePalette(preset)
        } label: {
            HStack(spacing: 6) {
                CircleShape()
                    .fill(preset.palette.keyword)
                    .frame(width: 9, height: 9)
                Text(L10n.tr(preset.title))
                    .font(.system(size: 11))
                    .foregroundColor(isSelected ? theme.editorColors.text : theme.editorColors.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangleShape(cornerRadius: 6)
                    .fill(isSelected ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.surface)
            )
        }
        .buttonStyle(DefaultButtonStyle())
    }

    private var codeAppearancePreview: some View {
        let palette = viewModel.codePalettePreset.palette
        let baseFont = AdaEditorCodeFont.font(
            family: viewModel.codeFontFamily,
            weight: viewModel.codeFontWeight,
            size: 13
        )
        let keywordFont = AdaEditorCodeFont.font(
            family: viewModel.codeFontFamily,
            weight: viewModel.keywordFontWeight,
            size: 13
        )
        return HStack(spacing: 0) {
            Text("func ")
                .font(keywordFont)
                .foregroundColor(palette.keyword)
            Text("update")
                .font(baseFont)
                .foregroundColor(palette.type)
            Text("() { ")
                .font(baseFont)
                .foregroundColor(palette.punctuation)
            Text("let ")
                .font(keywordFont)
                .foregroundColor(palette.keyword)
            Text("title = ")
                .font(baseFont)
                .foregroundColor(palette.plainText)
            Text("\"Ada\"")
                .font(baseFont)
                .foregroundColor(palette.string)
            Text(" }")
                .font(baseFont)
                .foregroundColor(palette.punctuation)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 42, maxHeight: 42)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .overlay {
            RoundedRectangleShape(cornerRadius: 6)
                .stroke(theme.editorColors.border, lineWidth: 1)
        }
    }

    private var settingsFooter: some View {
        let configuration = footerConfiguration
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if !configuration.status.isEmpty {
                    Text(L10n.tr(configuration.status))
                        .font(.system(size: 11))
                        .foregroundColor(theme.editorColors.muted)
                        .lineLimit(1)
                }
                Spacer()
                primaryButton(configuration.title, action: configuration.action)
                    .disabled(viewModel.selectedSection == .project && viewModel.editorViewModel?.isChangingProjectBuildSystem == true)
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            .background(theme.editorColors.surface)
        }
    }

    private var footerConfiguration: (title: String, status: String, action: () -> Void) {
        if viewModel.showsGraphics {
            return ("Apply", viewModel.generalSettingsStatusMessage, viewModel.applyGraphics)
        }
        if viewModel.selectedSection == .buildExport {
            return ("Save Build Settings", viewModel.buildExportSettingsStatusMessage, viewModel.applyBuildExportSettings)
        }
        if viewModel.selectedSection == .agent {
            return ("Save Agent Settings", viewModel.agent.settingsStatusMessage, {
                viewModel.agent.saveAgentSettings()
                if viewModel.agent.connectionIssue != nil { viewModel.selectedPage = "ACP CONNECTION" }
            })
        }
        guard let editorViewModel = viewModel.editorViewModel else {
            if viewModel.selectedSection == .general {
                return ("Done", "Appearance settings are saved automatically.", {})
            }
            return ("Apply", "", {})
        }

        switch viewModel.selectedSection {
        case .notifications,
            .achievements:
            return ("Done", "Settings are saved automatically.", {})
        case .general:
            return ("Apply", viewModel.generalSettingsStatusMessage, viewModel.applyGeneralSettings)
        case .buildExport:
            return ("Save Build Settings", viewModel.buildExportSettingsStatusMessage, viewModel.applyBuildExportSettings)
        case .project:
            let status =
                viewModel.runtimeSettingsStatusMessage.isEmpty
                ? editorViewModel.projectSettingsStatusMessage
                : viewModel.runtimeSettingsStatusMessage
            return ("Save Project Settings", status, viewModel.saveProjectSettings)
        case .agent:
            return ("Save Agent Settings", editorViewModel.agent.settingsStatusMessage, editorViewModel.agent.saveAgentSettings)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 12))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(
                    RoundedRectangleShape(cornerRadius: 6)
                        .fill(theme.editorColors.blue)
                )
        }
        .buttonStyle(DefaultButtonStyle())
    }
}
