@_spi(AdaEngine) import AdaEngine

struct EditorTopToolbarRegion: View {
    let viewModel: EditorViewModel
    let projectSwitcher: EditorProjectSwitcherViewModel
    let isRunDestinationMenuPresented: Bool
    let onToggleRunDestinationMenu: () -> Void
    let onToggleProjectSwitcher: () -> Void
    var sessionPanelPresented = false
    var onToggleSessionPanel: (() -> Void)?

    var body: some View {
        EditorTopToolbar(
            project: viewModel.project,
            isProjectSwitcherPresented: projectSwitcher.isPresented,
            isRunDestinationMenuPresented: isRunDestinationMenuPresented,
            viewModel: viewModel.toolbar,
            runDestination: viewModel.selectedRunDestination,
            isRunEnabled: canRun,
            isStopEnabled: viewModel.isProjectRunning,
            onToggleRunDestinationMenu: onToggleRunDestinationMenu,
            onToggleProjectSwitcher: onToggleProjectSwitcher,
            onRun: viewModel.runFromToolbar,
            onStop: viewModel.stopFromToolbar,
            onDebug: debugAction,
            onOpenCloud: { viewModel.presentSettings(.general) },
            interface: viewModel.interface,
            buildTargets: viewModel.project == nil ? nil : viewModel.buildTargets,
            canChangeBuildTarget: viewModel.canChangeBuildTarget,
            sessionPanelPresented: sessionPanelPresented,
            onToggleSessionPanel: onToggleSessionPanel,
            cinematicOpen: viewModel.cinematic.isOpen && viewModel.showBottomPanel && viewModel.toolStrip.activeLeftBottomTool == "animator",
            onOpenCinematic: cinematicAction,
            onMovieSettings: movieSettingsAction
        )
    }
    private var canShowCinematic: Bool {
        #if os(macOS) || os(Windows) || os(Linux)
        viewModel.project != nil
        #else
        false
        #endif
    }

    private var cinematicAction: (() -> Void)? {
        guard canShowCinematic else { return nil }
        return { viewModel.openCinematicPanel() }
    }

    private var movieSettingsAction: (() -> Void)? {
        guard canShowCinematic else { return nil }
        return { viewModel.presentSettings(.project, page: EditorSettingsPage.movieMaker) }
    }
    private var canRun: Bool {
        if viewModel.movieMaker.isBusy { return false }
        if viewModel.selectedRunDestination == .player {
            return !viewModel.isAdaPlayerBusy
        }
        return !viewModel.isProjectRunning
    }

    private var debugAction: (() -> Void)? {
        guard viewModel.selectedRunDestination != .player, viewModel.selectedRunDestination != .android, viewModel.selectedRunDestination != .visionOS else {
            return nil
        }
        return { viewModel.debugSelectedTarget() }
    }
}

struct EditorRunDestinationOverlay: View {
    let isPresented: Bool
    let selectedDestination: EditorRunDestination
    let toolbarHeight: Float
    let onDismiss: () -> Void
    let onSelect: (EditorRunDestination) -> Void
    var androidTargets: [EditorAndroidTarget] = []
    var selectedAndroidTargetID: String?
    var androidStatus = ""
    var onSelectAndroid: ((EditorAndroidTarget) -> Void)?
    var onRefreshAndroid: (() -> Void)?
    var onAndroidSettings: (() -> Void)?

    var body: some View {
        if isPresented {
            ZStack(anchor: .topTrailing) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture(perform: onDismiss)

                EditorRunDestinationMenu(
                    selectedDestination: selectedDestination,
                    onSelect: { destination in
                        onDismiss()
                        onSelect(destination)
                    },
                    androidTargets: androidTargets,
                    selectedAndroidTargetID: selectedAndroidTargetID,
                    androidStatus: androidStatus,
                    onSelectAndroid: { target in onDismiss(); onSelectAndroid?(target) },
                    onRefreshAndroid: onRefreshAndroid,
                    onAndroidSettings: { onDismiss(); onAndroidSettings?() }
                )
                .offset(
                    x: -EditorRunDestinationMenuLayout.trailingOffset,
                    y: EditorRunDestinationMenuLayout.topOffset(toolbarHeight: toolbarHeight)
                )
            }
            .zIndex(30)
        }
    }
}
