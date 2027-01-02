//
//  EditorWindow.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/31/22.
//

@_spi(AdaEngine) import AdaEngine
import Foundation

enum AdaEngineStyleContent {
    static let topToolbarLabels = ["Search Everywhere", "main_scene", "Run"]
    static let leftTopSidebarTools = [
        EditorToolStripItem(identifier: "fileTree", title: "File Tree", icon: "\u{E2C7}"),
        EditorToolStripItem(identifier: "sourceControl", title: "Source Control", icon: "\u{F1C4}"),
    ]
    static var leftBottomSidebarTools: [EditorToolStripItem] {
        var tools = [
            EditorToolStripItem(identifier: "logs", title: EditorDistribution.current == .standalone ? "Terminal" : "Logs", icon: "\u{EB8E}"),
            EditorToolStripItem(identifier: "build", title: "Build", icon: "\u{E869}")
        ]
        #if os(macOS) || os(Windows) || os(Linux)
            tools.append(EditorToolStripItem(identifier: "tools", title: "Tools", icon: "\u{E429}"))
        #endif
        tools.append(EditorToolStripItem(identifier: "debug", title: "Debug", icon: "\u{E868}"))
        tools.append(EditorToolStripItem(identifier: "animator", title: "Animator", icon: "\u{E71C}"))
        return tools
    }
    /// Tweaks is a desktop tool.
    private static var tweakTools: [EditorToolStripItem] {
        #if os(macOS) || os(Windows) || os(Linux)
            [EditorToolStripItem(identifier: "tweaks", title: "Tweaks", icon: "\u{E429}")]
        #else
            []
        #endif
    }
    static let rightSidebarTools = [
        EditorToolStripItem(identifier: "agentChat", title: "Agent Chat", icon: "\u{E65F}"),
        EditorToolStripItem(identifier: "inspector", title: "Inspector", icon: "\u{E88E}"),
    ] + tweakTools + [
        EditorToolStripItem(
            identifier: "projectDependencies",
            title: "Project Dependencies",
            icon: "\u{E48F}"
        ),
        EditorToolStripItem(
            identifier: "swiftPackageTasks",
            title: "Swift Package Tasks",
            icon: "\u{F720}"
        ),
        EditorToolStripItem(identifier: "plugins", title: "Plugins", icon: "\u{E87B}"),
        EditorToolStripItem(
            identifier: "projectSettings",
            title: "Project Settings",
            icon: "\u{E8B8}"
        ),
    ]
    static let projectTreeItems = ["src", "EngineLoop.ada", "Renderer.ada", "Main.ascn"]
    static let editorTabs = ["EngineLoop.ada", "Main.ascn"]
    static let sampleTextDocuments = [
        "src/EngineLoop.ada": """
        import AdaEngine

        @system
        struct EngineLoop {
            let fixedDelta = 1.0 / 60.0

            func update(scene: Scene, deltaTime: Float) {
                // Game simulation entry point.
                scene.physics.step(deltaTime)
            }
        }
        """
    ]
    static let defaultSceneModel = EditorSceneModel.default(projectName: "Main")
    static let defaultSceneContent =
        (try? defaultSceneModel.encodedYAML())
        ?? SceneDocumentFormat.defaultSceneYAML(projectName: "Main")
    static let defaultEditorDocuments: [EditorWorkbenchDocument] = [
        .text(
            EditorTextDocument(
                id: "text:src/EngineLoop.ada",
                title: "EngineLoop.ada",
                relativePath: "src/EngineLoop.ada",
                language: .ada,
                content: sampleTextDocuments["src/EngineLoop.ada"] ?? "",
                errorMessage: nil
            )
        ),
        .scene(
            EditorSceneDocument(
                id: "scene:Assets/Scenes/Main.ascn",
                title: "Main.ascn",
                relativePath: "Assets/Scenes/Main.ascn",
                absolutePath: nil,
                content: defaultSceneContent,
                sceneModel: defaultSceneModel,
                errorMessage: nil,
                isDirty: false,
                statusMessage: "Sample scene",
                loadSummary: EditorSceneFileLoader.summary(from: defaultSceneContent)
            )
        ),
    ]
    static let aiTitle = "Ada Intelligence"
    static let aiHint = "⌘L to Focus"
    static let aiPlaceholder = "Ask to generate logic, optimize shaders, or place objects..."
    static let aiChips = ["Refactor current scene", "Optimize render batches", "Auto-light"]
    static let inspectorScript = "DynamicBouncer.ada"
    static let inspectorScriptDescription = "Object bounces on contact"
    static let outputTabs = ["Problems", "Build", "Tests", "References", "Output", "Performance"]
    static let logLines: [String] = []
}

struct EditorWindowContentView: View {
    let project: EditorProjectReference?
    let usesNativeOrnaments: Bool
    @State private var viewModel: EditorViewModel
    @State private var projectSwitcher: EditorProjectSwitcherViewModel
    @State private var notificationOwner = UUID()
    @State private var isRunDestinationMenuPresented = false
    @State private var restoreRunDestinationFocus: (@MainActor () -> Void)?
    @Environment(\.viewProxy) private var viewProxy
    @Environment(\.theme) private var theme

    init(project: EditorProjectReference?, viewModel: EditorViewModel? = nil, usesNativeOrnaments: Bool = false) {
        self.project = project
        self.usesNativeOrnaments = usesNativeOrnaments
        self._viewModel = State(initialValue: viewModel ?? EditorViewModel(project: project))
        self._projectSwitcher = State(initialValue: EditorProjectSwitcherViewModel(currentProject: project))
    }

    private var editorContent: some View {
        GeometryReader { geometry in
            let metrics = AdaEngineStyleLayoutMetrics(size: geometry.size)
            VStack(spacing: metrics.workspaceSpacer) {
                EditorTopToolbarRegion(
                    viewModel: viewModel,
                    projectSwitcher: projectSwitcher,
                    isRunDestinationMenuPresented: isRunDestinationMenuPresented,
                    onToggleRunDestinationMenu: toggleRunDestinationMenu,
                    onToggleProjectSwitcher: toggleProjectPicker,
                    sessionPanelPresented: viewModel.isSessionPanelPresented,
                    onToggleSessionPanel: sessionPanelAction
                )
                .onAppear {
                    viewModel.startEditorSessionIfNeeded()
                }
                .frame(height: metrics.topToolbarHeight)
                .modifier(EditorWorkspaceHeader())
                .zIndex(10)

                #if os(macOS) || os(Windows) || os(Linux) || os(visionOS)
                    if viewModel.interface.mode == .agent {
                        EditorAgentWorkspace(viewModel: viewModel)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        EditorWorkspaceRegion(viewModel: viewModel, usesNativeOrnaments: usesNativeOrnaments)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                #else
                    EditorWorkspaceRegion(viewModel: viewModel, usesNativeOrnaments: usesNativeOrnaments)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                #endif

                EditorFooterRegion(viewModel: viewModel)
                    .frame(height: metrics.footerHeight)
                    .drawingGroup()
                    .background(AdaEngineStyleLayoutSpec.usesCompactWorkspace ? theme.editorColors.surface : .clear)
                    .overlay(anchor: .top) {
                        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                            RectangleShape().fill(theme.editorColors.border).frame(height: 1).allowsHitTesting(false)
                        }
                    }
            }
            .frame(
                minWidth: 0,
                maxWidth: .infinity,
                minHeight: 0,
                maxHeight: .infinity,
                alignment: .topLeading
            )
            .foregroundColor(theme.editorColors.text)
            .environment(\.metrics, metrics)
            .environment(\.cinematicPreview, viewModel.cinematic)
            .environment(\.sceneAuthor, viewModel)
            .onChange(of: viewModel.workbench.activeSceneDocument?.id) { previous, next in
                viewModel.switchSceneDock(from: previous, to: next)
            }
            .onChange(of: viewModel.isTerrainToolSelected) { old, new in
                if old, !new {
                    viewModel.leaveTerrainTool()
                }
            }
            .overlay(anchor: .bottomTrailing) {
                EditorNotificationOverlay(model: viewModel, size: geometry.size, workbenchID: notificationOwner)
            }
            .overlay(anchor: .top) {
                if !viewModel.toolbar.searchResults.isEmpty {
                    EditorProjectSearchResults(
                        items: viewModel.toolbar.searchResults,
                        width: metrics.toolbarSearchWidth,
                        onOpenSearchResult: { item in
                            viewModel.openSearchResult(item)
                        }
                    )
                    .frame(height: EditorProjectSearchResultsLayout.height(itemCount: viewModel.toolbar.searchResults.count))
                    .offset(y: EditorProjectSearchResultsLayout.topOffset(toolbarHeight: metrics.topToolbarHeight))
                }
            }
            .overlay(anchor: .topLeading) {
                if projectSwitcher.isPresented {
                    ZStack(anchor: .topLeading) {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .onTapGesture {
                                projectSwitcher.dismiss()
                            }

                        EditorProjectSwitcherPanel(
                            viewModel: projectSwitcher,
                            onOpenProject: { project in
                                ProjectEditorLauncher.openEditor(for: project)
                            }
                        )
                        .frame(width: EditorProjectSwitcherLayout.width, height: EditorProjectSwitcherLayout.height)
                        .offset(
                            x: EditorProjectSwitcherLayout.leadingOffset,
                            y: EditorProjectSwitcherLayout.topOffset(toolbarHeight: metrics.topToolbarHeight)
                        )
                    }
                    .zIndex(20)
                }
            }
            .overlay(anchor: .topTrailing) {
                runDestinationOverlay(toolbarHeight: metrics.topToolbarHeight)
                    .environment(\.metrics, metrics)
            }
            #if os(macOS) || os(Windows)
            .overlay(anchor: .topTrailing) {
                if viewModel.isSessionPanelPresented {
                    ScrollView(.vertical, showsIndicators: true) {
                        EditorSessionPanel(
                            project: viewModel.projectURL,
                            workbench: viewModel.workbench,
                            openSignIn: { viewModel.presentSettings(.general) },
                            close: { viewModel.isSessionPanelPresented = false }
                        )
                    }
                    .frame(width: min(380, max(0, geometry.size.width - 16)))
                    .frame(maxHeight: max(0, geometry.size.height - metrics.topToolbarHeight - 14))
                    .offset(x: -8, y: metrics.topToolbarHeight + 4)
                    .zIndex(29)
                }
            }
            #endif
            .overlay(anchor: .topTrailing) {
                if viewModel.buildTargets.isMenuPresented {
                    ZStack(anchor: .topTrailing) {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                            .onTapGesture { viewModel.buildTargets.isMenuPresented = false }
                        EditorBuildTargetMenu(viewModel: viewModel)
                            .offset(
                                x: -(metrics.toolbarRunControlsWidth + metrics.toolbarRunDestinationWidth + 40),
                                y: metrics.topToolbarHeight - 2
                            )
                    }.zIndex(31)
                }
            }
        }
        .padding(.all, AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 0 : 4)
        .background {
            EditorSafeAreaBackground()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            EditorAgentActivityOverlay(state: viewModel.agent.activityState, activityID: viewModel.agent.lastActivityID)
        }
    }

    private func runDestinationOverlay(toolbarHeight: Float) -> EditorRunDestinationOverlay {
        let refresh: (() -> Void)?
        let settings: (() -> Void)?
        if viewModel.supportsAndroidDestinations {
            refresh = { viewModel.refreshAndroidTargets() }
            settings = { viewModel.presentSettings(.buildExport, page: "ANDROID") }
        } else {
            refresh = nil
            settings = nil
        }
        return EditorRunDestinationOverlay(
            isPresented: isRunDestinationMenuPresented,
            selectedDestination: viewModel.selectedRunDestination,
            toolbarHeight: toolbarHeight,
            onDismiss: dismissRunDestinationMenu,
            onSelect: viewModel.selectRunDestination,
            androidTargets: viewModel.availableAndSelectedAndroidTargets,
            selectedAndroidTargetID: viewModel.selectedAndroidTargetID,
            androidStatus: viewModel.androidStatus,
            onSelectAndroid: viewModel.selectAndroidTarget,
            onRefreshAndroid: refresh,
            canInstallAPK: viewModel.canInstallAPK,
            onInstallAPK: androidAPKAction,
            onOpenXRSettings: openXRSettingsAction,
            onAndroidSettings: settings,
            editor: viewModel
        )
    }

    private var androidAPKAction: (() -> Void)? {
        #if os(macOS) || os(Windows)
        if viewModel.supportsAndroidDestinations {
            return { viewModel.installAndroidAPK() }
        }
        #endif
        return nil
    }

    private var openXRSettingsAction: (() -> Void)? {
        guard viewModel.supportsAndroidDestinations else { return nil }
        return { viewModel.presentSettings(.project, page: EditorSettingsPage.openXR) }
    }

    private var sessionPanelAction: (() -> Void)? {
        #if os(macOS) || os(Windows)
        return {
            isRunDestinationMenuPresented = false
            viewModel.buildTargets.isMenuPresented = false
            projectSwitcher.dismiss()
            viewModel.isSessionPanelPresented = true
        }
        #else
        return nil
        #endif
    }

    private func toggleProjectPicker() {
        isRunDestinationMenuPresented = false
        viewModel.buildTargets.isMenuPresented = false
        projectSwitcher.toggle()
    }

    private func toggleRunDestinationMenu() {
        guard viewModel.project != nil else {
            return
        }
        if isRunDestinationMenuPresented {
            dismissRunDestinationMenu()
            return
        }
        restoreRunDestinationFocus = viewProxy.captureFocusRestoration()
        if viewModel.supportsAndroidDestinations { viewModel.refreshAndroidTargets() }
        #if os(macOS) && canImport(GravityAOT)
        if viewModel.supportsAppleDestinations { viewModel.appleDestinations.refresh() }
        #endif
        projectSwitcher.dismiss()
        viewModel.buildTargets.isMenuPresented = false
        isRunDestinationMenuPresented = true
    }

    private func dismissRunDestinationMenu() {
        isRunDestinationMenuPresented = false
        if let restore = restoreRunDestinationFocus {
            restoreRunDestinationFocus = nil
            Task { @MainActor in
                await Task.yield()
                if !isRunDestinationMenuPresented { restore() }
            }
        }
    }

    var body: some View {
        let editor = viewModel
        // Keep the window presentation value small as editor overlays grow.
        AnyView(editorContent)
            #if os(macOS) || os(Windows)
            .background { EditorCLIWindowBinding(workspace: viewModel).allowsHitTesting(false) }
            #endif
            .fullScreenCover(
                isPresented: Binding(
                    get: { viewModel.buildTargets.isPresented },
                    set: { viewModel.buildTargets.isPresented = $0 }
                )
            ) {
                EditorBuildTargetsDialog(viewModel: viewModel)
            }
            .fullScreenCover(isPresented: viewModel.movieMakerPresentation) {
                EditorMovieMakerDialog(
                    model: viewModel.movieMaker,
                    canStart: viewModel.canStartMovie,
                    onStart: viewModel.startMovieRecording,
                    onBrowse: viewModel.browseMovieFolder,
                    onClose: {
                        viewModel.movieMaker.saveSettings()
                        viewModel.movieMaker.isPresented = false
                    },
                    onReveal: {
                        if let url = viewModel.movieMaker.outputURL { _ = viewModel.externalURLOpener(url.deletingLastPathComponent()) }
                    }
                )
            }
            .modifier(EditorStudioToolPermissionPresentation(host: viewModel.studioTools, presentation: .workspace))
            .modifier(EditorTextSearchPresentation(viewModel: viewModel))
            .modifier(EditorStudioExtensionInstallation(viewModel: viewModel))
            .fullScreenCover(isPresented: viewModel.isNewFileDialogPresentedBinding) {
                EditorNewFileDialog(viewModel: viewModel)
            }
            .fullScreenCover(
                item: Binding(
                    get: { viewModel.workbench.entityPickerRequest },
                    set: { viewModel.workbench.entityPickerRequest = $0 }
                )
            ) { request in
                EditorEntityPickerDialog(workbench: viewModel.workbench, request: request, viewport: viewModel.inspectorSidebar.numericViewport)
            }
            .fullScreenCover(
                item: Binding(
                    get: { viewModel.workbench.modifierPickerRequest },
                    set: { viewModel.workbench.modifierPickerRequest = $0 }
                )
            ) { request in
                EditorAddModifierDialog(model: request.model, nodeID: request.nodeID)
            }
            .fullScreenCover(isPresented: viewModel.inspectorSidebar.componentPickerPresentationBinding) {
                EditorAddComponentDialog(viewModel: viewModel.inspectorSidebar)
            }
            #if os(iOS)
                .fullScreenCover(
                    isPresented: Binding(
                        get: { viewModel.embeddedProjectPlay != nil },
                        set: { if !$0 { viewModel.stopEmbeddedProjectPlay() } }
                    )
                ) {
                    VStack(spacing: 0) {
                        HStack {
                            Text(viewModel.project?.name ?? L10n.tr("Play"))
                                .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                            Spacer()
                            Button(action: viewModel.stopEmbeddedProjectPlay) {
                                Text(L10n.tr("Stop")).padding(.horizontal, 12).frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                            .accessibilityIdentifier("AdaEditor.EmbeddedProjectPlay.Stop")
                        }
                        .padding(.horizontal, 12)
                        viewModel.embeddedProjectPlay?.view
                    }
                    .foregroundColor(theme.editorColors.text)
                    .background(theme.editorColors.background)
                }
                .fullScreenCover(item: viewModel.settingsPresentationBinding) { section in
                    EditorSettingsWindowView(
                        viewModel: EditorSettingsWindowViewModel(
                            editorViewModel: viewModel,
                            selectedSection: section,
                            selectedPage: viewModel.requestedSettingsPage
                        ),
                        showsCloseButton: true
                    )
                    .theme(.adaEditor)
                }
            #endif
            .alert(
                "Delete item?",
                isPresented: viewModel.isDeleteProjectItemAlertPresentedBinding,
                presenting: viewModel.pendingDeleteProjectItem,
                actions: { item in
                    Button(L10n.text("Cancel"), role: .cancel) {}
                    Button(L10n.text("Delete"), role: .destructive) {
                        viewModel.deleteProjectItem(item)
                    }
                },
                message: { item in
                    Text(L10n.text("\(item.title) will be permanently deleted from the project."))
                }
            )
            .menuBar(
                EditorMenuBar.makeMenus(workspace: viewModel, includesAssetStore: viewModel.projectURL != nil) { [weak editor] command in
                    editor?.handleMenuCommand(command) ?? false
                },
                foregroundColor: theme.editorColors.text,
                backgroundColor: theme.editorColors.surface
            )
            .onChange(of: viewModel.studioToolLaunchers) { old, new in
                viewModel.retireUnavailableStudioToolLaunchers(old, new)
            }
            .keyboardShortcuts(editorKeyboardShortcuts)
            .onChange(of: viewModel.isSessionPanelPresented) { _, isPresented in
                guard isPresented else {
                    return
                }
                isRunDestinationMenuPresented = false
                viewModel.buildTargets.isMenuPresented = false
                projectSwitcher.dismiss()
            }
            #if os(macOS) || os(Windows) || os(Linux)
                .onChange(of: viewModel.settingsPresentationToken) { _, _ in
                    guard let section = viewModel.requestedSettingsSection else {
                        return
                    }
                    EditorSettingsWindowController.open(
                        editorViewModel: viewModel,
                        selectedSection: section,
                        selectedPage: viewModel.requestedSettingsPage
                    )
                }
            #endif
            .task {
                RuntimeLogStore.shared.setEnabled(true)
                while !Task.isCancelled {
                    await viewModel.collectRuntimeLogs()
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                }
            }
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    // The branch can also change in a terminal while the editor stays open.
                    await viewModel.refreshSourceControlFooter()
                }
            }
            .onAppear {
                EditorAgentMCPTools.shared.activate(viewModel)
                viewModel.startStudioTools()
                viewModel.startProjectFileWatching()
                EditorNotificationRouter.shared.attach(viewModel)
                #if os(macOS) || os(Windows) || os(Linux)
                    if EditorDistribution.current == .standalone {
                        Task { await EditorCLISetup.shared.workbenchDidOpen(owner: notificationOwner) }
                    }
                #endif
                EditorMenuCommandRouter.shared.install(owner: editor) { [weak editor] command in
                    editor?.handleMenuCommand(command) ?? false
                }
                EditorSearchShortcutMonitor.shared.start()
                EditorNavigationMouseShortcutMonitor.shared.start(
                    back: { [weak editor] in editor?.navigateBack() },
                    forward: { [weak editor] in editor?.navigateForward() }
                )
            }
            .onChange(of: viewModel.projectURL) { previous, current in
                if let previous, previous != current {
                    EditorSessionController.shared.endHosting(project: previous)
                }
            }
            .onDisappear {
                if let project = viewModel.projectURL {
                    EditorSessionController.shared.endHosting(project: project)
                }
                #if os(macOS) || os(Windows) || os(Linux)
                    if viewModel.buildingWindowPlayer || viewModel.windowPlayer != nil { viewModel.cancelWorkspaceCommand() }
                #endif
                #if os(macOS) && canImport(GravityAOT)
                    if viewModel.appleBuildActive { viewModel.cancelWorkspaceCommand() }
                #endif
                viewModel.terminals.stop()
                viewModel.tests.stopDiscovery()
                EditorAgentMCPTools.shared.deactivate(viewModel)
                viewModel.disconnectAdaPlayer()
                viewModel.playerPairingWindow?.close()
                viewModel.playerPairingWindow = nil
                viewModel.stopProjectFileWatching()
                viewModel.studioTools.close()
                viewModel.workbench.animationService?.invalidatePendingWork()
                viewModel.movieMaker.cancel()
                EditorNotificationRouter.shared.detach(viewModel)
                viewModel.debugger.stop()
                EditorMenuCommandRouter.shared.uninstall(owner: viewModel)
                EditorSearchShortcutMonitor.shared.stop()
                EditorNavigationMouseShortcutMonitor.shared.stop()
            }
            .debugOverlay(viewModel.showsDebugOverlay ?? .off)
            // Last, so panels and dialogs get it too: without it text carets take the system accent colour.
            .theme(.adaEditor)
    }

    private var editorKeyboardShortcuts: [KeyboardShortcutAction] {
        var shortcuts = EditorHistoryShortcuts.actions { EditorMenuCommandRouter.shared.perform($0) } + [
            KeyboardShortcutAction(.f, modifiers: .command, exactModifiers: true) {
                _ = viewModel.handleMenuCommand(.findInFile)
            },
            KeyboardShortcutAction(.s, modifiers: .command, exactModifiers: true) {
                viewModel.saveActiveDocument()
            },
            KeyboardShortcutAction(.leftBracket, modifiers: .command, exactModifiers: true) {
                viewModel.navigateBack()
            },
            KeyboardShortcutAction(.rightBracket, modifiers: .command, exactModifiers: true) {
                viewModel.navigateForward()
            },
            KeyboardShortcutAction(.plus, modifiers: .command) {
                viewModel.workbench.increaseCodeFontSize()
            },
            KeyboardShortcutAction(.equals, modifiers: .command) {
                viewModel.workbench.increaseCodeFontSize()
            },
            KeyboardShortcutAction(.minus, modifiers: .command) {
                viewModel.workbench.decreaseCodeFontSize()
            },
            KeyboardShortcutAction(.num0, modifiers: .command) {
                viewModel.workbench.resetCodeFontSize()
            },
            KeyboardShortcutAction(.plus, modifiers: .control) {
                viewModel.workbench.increaseCodeFontSize()
            },
            KeyboardShortcutAction(.equals, modifiers: .control) {
                viewModel.workbench.increaseCodeFontSize()
            },
            KeyboardShortcutAction(.minus, modifiers: .control) {
                viewModel.workbench.decreaseCodeFontSize()
            },
            KeyboardShortcutAction(.num0, modifiers: .control) {
                viewModel.workbench.resetCodeFontSize()
            },
        ]
        if isRunDestinationMenuPresented {
            shortcuts.append(KeyboardShortcutAction(.escape, exactModifiers: true, action: dismissRunDestinationMenu))
        }
        #if os(macOS) || os(Windows) || os(Linux)
            shortcuts += [
                EditorWorkspaceShortcut.projectPicker.action(toggleProjectPicker),
                EditorWorkspaceShortcut.mode.action {
                    viewModel.interface.mode = viewModel.interface.mode == .editor ? .agent : .editor
                },
                EditorWorkspaceShortcut.signIn.action {
                    EditorCloudAccount.shared.openFromToolbar {
                        viewModel.presentSettings(.general)
                    }
                },
                EditorWorkspaceShortcut.runDestination.action(toggleRunDestinationMenu),
                EditorWorkspaceShortcut.runTarget.action {
                    if viewModel.canRunFromToolbar { viewModel.runFromToolbar() }
                },
                EditorWorkspaceShortcut.debugTarget.action {
                    guard viewModel.canRunFromToolbar, viewModel.selectedRunDestination != .player,
                          viewModel.selectedRunDestination != .android, viewModel.selectedRunDestination != .visionOS else { return }
                    viewModel.debugSelectedTarget()
                },
                EditorWorkspaceShortcut.stopTarget.action {
                    if viewModel.isProjectRunning { viewModel.stopFromToolbar() }
                },
            ]
            for item in viewModel.toolStrip.leftTopTools {
                if let shortcut = EditorWorkspaceShortcut.toolStrip[item.identifier] {
                    shortcuts.append(shortcut.action { viewModel.activateLeftTopTool(item) })
                }
            }
            for item in viewModel.toolStrip.leftBottomTools {
                if let shortcut = EditorWorkspaceShortcut.toolStrip[item.identifier] {
                    shortcuts.append(shortcut.action { viewModel.activateLeftBottomTool(item) })
                }
            }
            for item in viewModel.toolStrip.rightTools {
                if let shortcut = EditorWorkspaceShortcut.toolStrip[item.identifier] {
                    shortcuts.append(shortcut.action { viewModel.activateRightTool(item) })
                }
            }
        #endif
        #if os(Windows)
            return shortcuts + [
                KeyboardShortcutAction(.w, modifiers: [.control, .shift], exactModifiers: true) {
                    EditorMenuCommandRouter.shared.perform(.closeEditor)
                },
                KeyboardShortcutAction(.w, modifiers: [.control, .alt], exactModifiers: true) {
                    viewModel.handleMenuCommand(.closeAllEditorTabs)
                },
                KeyboardShortcutAction(.w, modifiers: .control, exactModifiers: true) {
                    viewModel.handleMenuCommand(.closeEditorTab)
                },
            ]
        #else
            return shortcuts
        #endif
    }
}

private struct EditorWorkspaceRegion: View {
    let viewModel: EditorViewModel
    let usesNativeOrnaments: Bool
    @Environment(\.metrics) private var metrics

    var body: some View {
        GeometryReader { geometry in
            let stripWidth: Float = usesNativeOrnaments ? 0 : metrics.toolStripWidth
            let workspaceWidth = max(0, geometry.size.width - stripWidth * 2)

            ZStack(anchor: .topLeading) {
                EditorWorkspaceView(
                    viewModel: viewModel,
                    leftPanel: {
                        EditorLeftSidebarContent(viewModel: viewModel)
                    },
                    mainPanel: {
                        EditorDocumentWorkbench(viewModel: viewModel, showsDocumentTabs: !usesNativeOrnaments)
                    },
                    rightPanel: {
                        EditorRightSidebarContent(viewModel: viewModel)
                    },
                    bottomPanel: {
                        if viewModel.isStudioToolsSelected {
                            EditorStudioToolsDock(viewModel: viewModel)
                        } else if viewModel.usesAuthoringDock && viewModel.toolStrip.activeLeftBottomTool == "animator" {
                            EditorAuthoringDock(viewModel: viewModel)
                        } else if viewModel.toolStrip.activeLeftBottomTool == "animator" {
                            EditorAnimationPanel(viewModel: viewModel)
                        } else if viewModel.toolStrip.activeLeftBottomTool == "debug" {
                            EditorDebugPanel(debugger: viewModel.debugger)
                        } else {
                            EditorBottomPanel(viewModel: viewModel)
                        }
                    }
                )
                .frame(width: workspaceWidth, height: geometry.size.height)
                .offset(x: stripWidth)

                if !usesNativeOrnaments {
                    EditorLeftToolStrip(
                        viewModel: viewModel,
                        onSelectTopTool: { item in
                            viewModel.activateLeftTopTool(item)
                        },
                        onSelectBottomTool: { item in
                            viewModel.activateLeftBottomTool(item)
                        }
                    )
                    .frame(width: stripWidth, height: geometry.size.height)
                    .drawingGroup()

                    EditorRightToolStrip(
                        viewModel: viewModel,
                        onSelectTool: { item in
                            viewModel.activateRightTool(item)
                        }
                    )
                    .frame(width: stripWidth, height: geometry.size.height)
                    .drawingGroup()
                    .offset(x: stripWidth + workspaceWidth)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .frame(
            minWidth: 0,
            maxWidth: .infinity,
            minHeight: 0,
            maxHeight: .infinity,
            alignment: .topLeading
        )
    }
}

struct EditorLeftSidebarContent: View {
    let viewModel: EditorViewModel
    var tool: String?

    var body: some View {
        let active = tool ?? viewModel.toolStrip.activeLeftTopTool
        if let launcher = viewModel.studioTool(for: active) {
            EditorStudioToolDestinationView(model: viewModel, launcher: launcher).id(launcher.id)
        } else if active == "sourceControl" {
            EditorSourceControlSidebar(viewModel: viewModel)
        } else {
            EditorProjectSidebar(
                viewModel: viewModel.projectSidebar,
                projectRootItem: viewModel.projectRootSidebarItem,
                onOpenItem: { item in
                    viewModel.openProjectItem(item)
                },
                onOpenRawItem: { item in
                    viewModel.openProjectItemAsRaw(item)
                },
                onNewFile: { kind in
                    viewModel.presentNewFileDialog(kind: kind)
                },
                onImportAssets: {
                    viewModel.importAssets()
                },
                onDropFiles: { urls in
                    viewModel.importDroppedFiles(from: urls)
                },
                onRevealItem: { item in
                    viewModel.revealProjectItem(item)
                },
                onOpenInDefaultApplication: { item in
                    viewModel.openProjectItemInDefaultApplication(item)
                },
                onOpenInTerminal: { item in
                    viewModel.openProjectItemInTerminal(item)
                },
                onFindInFolder: { item in
                    viewModel.findInProjectFolder(item)
                },
                onFindInProjectRoot: {
                    viewModel.findInProjectRoot()
                },
                onCopyPath: { item, relative in
                    viewModel.copyProjectItemPath(item, relative: relative)
                },
                onDeleteItem: { item in
                    viewModel.presentDeleteProjectItemAlert(item)
                },
                onRevealActiveFile: { viewModel.revealActiveDocumentInProjectTree() },
                isRevealActiveFileEnabled: viewModel.canRevealActiveDocumentInProjectTree,
                onOpenDependencies: { _ = viewModel.handleMenuCommand(.showProjectDependencies) }
            )
        }
    }
}

struct EditorRightSidebarContent: View {
    let viewModel: EditorViewModel

    var body: some View {
        if let launcher = viewModel.studioTool(for: viewModel.toolStrip.activeRightTool) {
            EditorStudioToolDestinationView(model: viewModel, launcher: launcher).id(launcher.id)
        } else if viewModel.toolStrip.activeRightTool == "agentChat" {
            EditorAgentSidebar(viewModel: viewModel.agent, onOpenCatalog: { viewModel.presentSettings(.agent) })
        } else if viewModel.toolStrip.activeRightTool == "tweaks" {
            EditorTweaksSidebar(
                model: viewModel.tweaks,
                isPlaying: viewModel.playModeState.isPlaying,
                onAskAgent: { viewModel.draftAgentRequest($0) },
                onOpenScene: { viewModel.openScene(atRelativePath: $0) }
            )
        } else if viewModel.toolStrip.activeRightTool == "studioTools" {
            EditorStudioToolsSidebar(
                host: viewModel.studioTools,
                viewModel: viewModel,
                onOpenSettings: {
                    viewModel.presentSettings(.project, page: EditorSettingsPage.studioTools)
                }
            )
        } else if viewModel.toolStrip.activeRightTool == "inspector" {
            // Reading the active document would rebuild the scene Inspector on every selection, dirty flag
            // and status change. The scene Inspector follows its own view model instead.
            let showsSceneInspector = viewModel.workbench.activeDocumentIsScene
            EditorContextualInspector(
                document: showsSceneInspector ? nil : viewModel.workbench.activeDocument,
                showsSceneInspector: showsSceneInspector,
                workbench: viewModel.workbench,
                sceneInspectorViewModel: viewModel.inspectorSidebar,
                resourceRootURL: viewModel.projectAssetsURL
            )
            .id(showsSceneInspector)
        } else {
            EditorProjectToolSidebar(viewModel: viewModel)
        }
    }
}

private struct EditorFooterRegion: View {
    let viewModel: EditorViewModel

    var body: some View {
        HStack(spacing: 4) {
            EditorFooter(
                viewModel: viewModel.footer,
                activities: viewModel.activeActivities,
                onOpenActivity: {
                    viewModel.notificationTab = .activity
                    viewModel.showsNotifications = true
                }
            )
            .frame(maxWidth: .infinity)
            EditorNotificationBell(model: viewModel)
        }
    }
}

struct EditorResizeHandle: View {
    enum Axis {
        case horizontal
        case vertical
    }

    let axis: Axis
    let onResize: (Size) -> Void
    let onResizeEnded: () -> Void
    let usesReleasePosition: Bool
    var showsGrip = false
    var showsDivider = false
    let hitSize: Float

    @State private var isHovered = false
    @State private var isDragging = false
    @Environment(\.theme) private var theme

    init(
        axis: Axis,
        onResize: @escaping (Size) -> Void = { _ in },
        onResizeEnded: @escaping () -> Void = {},
        usesReleasePosition: Bool = false,
        showsGrip: Bool = false,
        showsDivider: Bool = false,
        hitSize: Float = AdaEngineStyleLayoutSpec.dividerHitSize
    ) {
        self.axis = axis
        self.onResize = onResize
        self.onResizeEnded = onResizeEnded
        self.usesReleasePosition = usesReleasePosition
        self.showsGrip = showsGrip
        self.showsDivider = showsDivider
        self.hitSize = hitSize
    }

    @ViewBuilder
    var body: some View {
        switch axis {
        case .horizontal:
            hitArea
                .frame(width: hitSize)
                .frame(maxHeight: .infinity)
        case .vertical:
            hitArea
                .frame(height: hitSize)
                .frame(maxWidth: .infinity)
        }
    }

    private var hitArea: some View {
        RectangleShape()
            .fill(Color.clear)
            .overlay {
                if showsDivider {
                    RectangleShape()
                        .fill(theme.editorColors.border)
                        .frame(width: axis == .horizontal ? 1 : nil, height: axis == .vertical ? 1 : nil)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("AdaEditor.ResizeHandle.Divider")
                }
            }
            .overlay {
                if showsGrip {
                    RoundedRectangleShape(cornerRadius: 1.5)
                        .fill(isHovered || isDragging ? theme.editorColors.blue : theme.editorColors.muted.opacity(0.6))
                        .frame(width: axis == .horizontal ? 3 : 28, height: axis == .vertical ? 3 : 28)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("AdaEditor.ResizeHandle.Grip")
                }
            }
            .overlay {
                if isHovered || isDragging {
                    RoundedRectangleShape(cornerRadius: 1.5)
                        .fill(theme.editorColors.blue)
                        .frame(width: axis == .horizontal ? 3 : nil, height: axis == .vertical ? 3 : nil)
                        .accessibilityIdentifier("AdaEditor.ResizeHandle.Highlight")
                        .padding(axis == .horizontal ? .vertical : .horizontal, 4)
                        .allowsHitTesting(false)
                }
            }
            .drawingGroup()
            .gesture(
                DragGesture(minimumDistance: 1)
                    .coalescingMouseMoves()
                    .requiringMouseRelease(usesReleasePosition)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                        }
                        onResize(value.translation)
                    }
                    .onEnded { value in
                        if usesReleasePosition && isDragging {
                            onResize(value.translation)
                        }
                        isDragging = false
                        onResizeEnded()
                    }
                    .onCancelled {
                        isDragging = false
                        onResizeEnded()
                    }
            )
            .cursorShape(cursorShape)
            .onHover { isHovered = $0 }
    }

    private var cursorShape: Input.CursorShape {
        switch axis {
        case .horizontal:
            return .resizeLeftRight
        case .vertical:
            return .resizeUpDown
        }
    }
}

extension Glass {
    private static func editorWindowBackground(theme: Theme) -> Glass {
        var glass = Self.regular
        glass.blurRadius = 24
        glass.glassTintStrength = 0.72
        glass.edgeShadowStrength = 0
        glass.tintColor = theme.editorColors.background.opacity(0.18)
        return glass
    }
}
