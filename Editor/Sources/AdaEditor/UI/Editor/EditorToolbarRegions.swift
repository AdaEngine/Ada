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
            isRunEnabled: viewModel.canRunFromToolbar,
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
            onMovieSettings: movieSettingsAction,
            destinationName: destinationLabel.0,
            destinationSymbol: destinationLabel.1
        )
    }
    private var destinationLabel: (String?, String?) {
        if viewModel.selectedRunDestination == .android {
            let item = viewModel.selectedAndroidTarget
            return (
                item?.name ?? viewModel.lastSelectedAndroidTarget?.name ?? L10n.tr("Choose Device"),
                item?.isAvailable == true ? item?.pickerSymbol : "\u{E002}"
            )
        }
        #if os(macOS) && canImport(GravityAOT)
        if viewModel.supportsAppleDestinations {
            let item = viewModel.appleDestinations.selected ?? (viewModel.selectedRunDestination == .macOS ? .mac : nil)
            if let item, item.platform.editor == viewModel.selectedRunDestination {
                let name = item.buildOnly || item.kind == .local ? L10n.tr(item.name) : item.title
                return (name, item.available ? item.icon : "\u{E002}")
            }
            if viewModel.usesAppleBuild {
                return (L10n.tr("Choose Device"), "\u{E325}")
            }
        }
        #endif
        return (viewModel.selectedRunDestination.pickerLabel, nil)
    }

    private var canShowCinematic: Bool {
        #if os(macOS) || os(Windows) || os(Linux)
        viewModel.project != nil
        #else
        false
        #endif
    }

    private var cinematicAction: (() -> Void)? {
        guard canShowCinematic else {
            return nil
        }
        return { viewModel.openCinematicPanel() }
    }

    private var movieSettingsAction: (() -> Void)? {
        guard canShowCinematic else {
            return nil
        }
        return { viewModel.presentSettings(.project, page: EditorSettingsPage.movieMaker) }
    }

    private var debugAction: (() -> Void)? {
        #if os(iOS)
        return nil
        #else
        #if os(macOS) && canImport(GravityAOT)
        if viewModel.usesAppleBuild {
            return nil
        }
        #endif
        guard viewModel.selectedRunDestination != .player, viewModel.selectedRunDestination != .android, viewModel.selectedRunDestination != .visionOS else {
            return nil
        }
        return { viewModel.debugSelectedTarget() }
        #endif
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
    var canInstallAPK = false
    var onInstallAPK: (() -> Void)?
    var onOpenXRSettings: (() -> Void)?
    var onAndroidSettings: (() -> Void)?
    var editor: EditorViewModel?
    @Environment(\.metrics) private var metrics

    var body: some View {
        if isPresented {
            ZStack(anchor: .topTrailing) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture(perform: onDismiss)

                #if os(macOS) && canImport(GravityAOT)
                if let editor, editor.supportsAppleDestinations {
                    EditorAppleDestinationMenu(model: editor, dismiss: onDismiss)
                        .offset(x: -min(156, max(8, metrics.size.width - 396)), y: toolbarHeight)
                } else {
                    standardMenu
                }
                #else
                standardMenu
                #endif
            }
            .zIndex(30)
        }
    }

    private var standardMenu: some View {
        let menu = EditorRunDestinationMenu(
            selectedDestination: selectedDestination,
            onSelect: { destination in
                onDismiss()
                onSelect(destination)
            },
            androidTargets: androidTargets,
            selectedAndroidTargetID: selectedAndroidTargetID,
            androidStatus: androidStatus,
            onSelectAndroid: selectAndroid,
            onRefreshAndroid: onRefreshAndroid,
            onAndroidSettings: androidSettingsAction,
            destinations: editor?.pickerDestinations ?? EditorRunDestination.toolbarDestinations,
            canSelect: editor?.canChangeBuildTarget ?? true,
            onDismiss: onDismiss,
            availableSize: metrics.size.width > 0 ? metrics.size : nil,
            toolbarHeight: toolbarHeight,
            onForgetAndroidRun: forgetAndroidRunAction,
            canInstallAPK: canInstallAPK,
            onInstallAPK: dismissing(onInstallAPK),
            onOpenXRSettings: dismissing(onOpenXRSettings)
        )
        return menu.offset(x: -8, y: toolbarHeight)
    }

    private func selectAndroid(_ target: EditorAndroidTarget) {
        onDismiss()
        onSelectAndroid?(target)
    }

    private var androidSettingsAction: (() -> Void)? {
        dismissing(onAndroidSettings)
    }

    private func dismissing(_ action: (() -> Void)?) -> (() -> Void)? {
        guard let action else { return nil }
        return {
            onDismiss()
            action()
        }
    }

    private var forgetAndroidRunAction: (() -> Void)? {
        guard let editor, editor.androidStopNeedsRecovery, editor.workspaceTask == nil else {
            return nil
        }
        return { editor.forgetAndroidRun() }
    }
}
