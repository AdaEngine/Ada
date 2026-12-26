@_spi(AdaEngine) import AdaEngine

struct EditorTopToolbar: View {
    static let searchAccessibilityIdentifier = "AdaEditor.ProjectSearch"
    static let projectSwitcherAccessibilityIdentifier = "AdaEditor.ProjectSwitcher.Button"
    static let overflowBreakpoint: Float = 900
    static let projectSwitcherIconAccessibilityIdentifier = "AdaEditor.ProjectSwitcher.Icon"

    let project: EditorProjectReference?
    let isProjectSwitcherPresented: Bool
    let isRunDestinationMenuPresented: Bool
    let viewModel: EditorToolbarViewModel
    let runDestination: EditorRunDestination
    let isRunEnabled: Bool
    let isStopEnabled: Bool
    let onToggleRunDestinationMenu: () -> Void
    let onToggleProjectSwitcher: () -> Void
    let onRun: () -> Void
    let onStop: () -> Void
    var onDebug: (() -> Void)?
    var onOpenCloud: (() -> Void)?
    var cloudAccount = EditorCloudAccount.shared
    var interface: EditorInterfaceState?
    var buildTargets: EditorBuildTargetsModel?
    var canChangeBuildTarget = true
    var sessionPanelPresented = false
    var onToggleSessionPanel: (() -> Void)?
    var cinematicOpen = false
    var onOpenCinematic: (() -> Void)?
    var onMovieSettings: (() -> Void)?
    var destinationName: String?
    var destinationSymbol: String?

    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }
    private var usesOverflow: Bool { compact && metrics.size.width < Self.overflowBreakpoint }
    private var projectSwitcherWidth: Float { max(42, metrics.toolbarProjectSwitcherWidth) }
    private var projectSwitcherTitle: String {
        guard let project else {
            return L10n.tr("Switch Project")
        }
        return L10n.text("Switch Project: \(project.name)")
    }

    var body: some View {
        EditorToolbarLayout(searchWidth: metrics.toolbarSearchWidth) {
            HStack(spacing: compact ? 6 : 12) {
                #if os(macOS)
                Color.clear
                    .frame(width: metrics.toolbarWindowControlClearance + (compact ? 8 : 0), height: 1)
                #endif
                projectSwitcherButton
                #if os(macOS) || os(Windows) || os(Linux) || os(visionOS)
                if let interface {
                    EditorInterfaceModeSwitcher(state: interface)
                }
                #endif
            }
            .drawingGroup()

            SearchBar(text: viewModel.searchTextBinding, prompt: viewModel.searchPrompt)
                .searchBarStyle(EditorToolbarSearchBarStyle(theme: theme))
                .editorCommandHelp("Search Project Files", shortcut: L10n.text("Double Shift"))
                .accessibilityIdentifier(Self.searchAccessibilityIdentifier)

            HStack(spacing: compact ? 4 : 12) {
                if !compact {
                    EditorAICreditsBadge(compact: true, onOpen: onOpenCloud)
                }
                EditorUpdateButton()
                if usesOverflow {
                    toolbarOverflow
                } else if let buildTargets {
                    EditorBuildTargetButton(model: buildTargets, enabled: canChangeBuildTarget)
                        .editorCommandHelp("Build Target")
                }
                if !compact, let onToggleSessionPanel {
                    EditorSceneToolbarButton(
                        title: "Session",
                        symbol: "\u{E157}",
                        identifier: "AdaEditor.Session.ToolbarButton",
                        isSelected: sessionPanelPresented,
                        restingFill: theme.editorColors.surfaceElevated,
                        action: onToggleSessionPanel
                    )
                }
                if !usesOverflow {
                    runDestinationControls
                }
                runStopControls
                if !usesOverflow, let onOpenCinematic, let onMovieSettings {
                    toolbarGroup {
                        EditorSceneToolbarButton(
                            title: "Animation",
                            symbol: "\u{E02C}",
                            identifier: "AdaEditor.Toolbar.Animation",
                            isSelected: cinematicOpen,
                            size: 30,
                            emphasized: true,
                            action: onOpenCinematic
                        )
                        EditorSceneToolbarButton(
                            title: "Movie Settings",
                            symbol: "\u{E8B8}",
                            identifier: "AdaEditor.Toolbar.MovieSettings",
                            size: 30,
                            emphasized: true,
                            action: onMovieSettings
                        )
                    }
                }
                if compact {
                    accountControl
                }
            }
            .padding(.trailing, compact ? 8 : 16)
        }
        .frame(maxWidth: .infinity)
    }

    private var projectSwitcherButton: some View {
        let showsName = metrics.toolbarProjectSwitcherWidth > 32
        let disclosureWidth: Float = compact ? 12 : 15
        return Button(action: onToggleProjectSwitcher) {
            HStack(spacing: 6) {
                Text("\u{E2C7}")
                    .font(AdaEditorMaterialSymbolFont.font(size: compact ? AdaEngineStyleLayoutSpec.workspaceIconSize : 16))
                    .frame(width: 18)
                    .accessibilityIdentifier(Self.projectSwitcherIconAccessibilityIdentifier)
                if showsName {
                    Text(project?.name ?? L10n.text("Projects"))
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .frame(width: projectSwitcherWidth - disclosureWidth - 46, alignment: .leading)
                }
                Text(isProjectSwitcherPresented ? "\u{E5CE}" : "\u{E5CF}")
                    .font(AdaEditorMaterialSymbolFont.font(size: Double(disclosureWidth)))
                    .frame(width: disclosureWidth)
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, showsName ? 8 : 0)
            .frame(width: projectSwitcherWidth, height: 30)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .background {
            if compact {
                RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated)
            }
        }
        .overlay {
            if compact { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
        }
        .editorCommandHelp(projectSwitcherTitle, shortcut: EditorWorkspaceShortcut.projectPicker.label, localizesTitle: false, anchor: .topLeading)
        .accessibilityLabel(projectSwitcherTitle)
        .accessibilityIdentifier(Self.projectSwitcherAccessibilityIdentifier)
    }

    private var accountMenuItems: [ContextMenuCommand] {
        let creditsTitle: String
        if let balance = cloudAccount.aiCredits.balance {
            creditsTitle = "\(L10n.tr("AI credits")) · \(EditorAICreditAmount.text(balance.available))"
        } else {
            creditsTitle = L10n.text("AI credits")
        }
        var items = [
            ContextMenuCommand(title: "Ada Cloud", isHeading: true),
            accountMenuItem(creditsTitle, glyph: "\u{E65F}", action: onOpenCloud),
        ]
        if let interface {
            items.append(accountMenuItem(L10n.text("Open Agent"), glyph: "\u{E65F}") {
                interface.mode = .agent
            })
        }
        if let onToggleSessionPanel {
            items.append(accountMenuItem(
                L10n.text("Share Session…"),
                glyph: "\u{E157}",
                shortcut: EditorWorkspaceShortcut.shareSession.label,
                action: onToggleSessionPanel
            ))
        }
        items.append(accountMenuItem(L10n.text("Ada Cloud Account"), glyph: "\u{E8B8}", action: onOpenCloud))
        return items
    }

    @ViewBuilder
    private var accountControl: some View {
        if cloudAccount.accountID != nil {
            ContextMenuButton(items: accountMenuItems, workbenchStyle: true) {
                Text("\u{E853}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 24))
                    .foregroundColor(theme.editorColors.controlInfo)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 17))
            .editorCommandHelp("Ada Cloud Account")
            .accessibilityLabel(L10n.text("Ada Cloud Account"))
            .accessibilityIdentifier("AdaEditor.Toolbar.Account")
            .task { await cloudAccount.refreshAICredits() }
        } else {
            Button { cloudAccount.openFromToolbar(onAccountSettings: onOpenCloud) } label: {
                HStack(spacing: 5) {
                    Text("\u{E853}").font(AdaEditorMaterialSymbolFont.font(size: 18))
                        .foregroundColor(theme.editorColors.controlInfo)
                    Text(L10n.text("Sign in")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated) }
            .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
            .disabled(cloudAccount.busy)
            .editorCommandHelp("Sign in to Ada Cloud", shortcut: EditorWorkspaceShortcut.signIn.label)
            .accessibilityIdentifier("AdaEditor.Toolbar.Account")
        }
    }

    private func accountMenuItem(
        _ title: String, glyph: String, shortcut: String? = nil, action: (() -> Void)?
    ) -> ContextMenuCommand {
        ContextMenuCommand(
            title: title,
            symbol: AdaEditorMaterialSymbolFont.menuSymbol(glyph),
            shortcutLabel: shortcut,
            isEnabled: action != nil,
            action: action
        )
    }

    private var toolbarOverflow: some View {
        var items: [ContextMenuCommand] = []
        if let buildTargets {
            let openTarget: (() -> Void)? = canChangeBuildTarget ? { buildTargets.isMenuPresented.toggle() } : nil
            items.append(accountMenuItem(L10n.tr("Build Target"), glyph: "\u{E869}", action: openTarget))
        }
        items.append(accountMenuItem(
            L10n.tr("Run Destination"),
            glyph: "\u{E30C}",
            shortcut: EditorWorkspaceShortcut.runDestination.label,
            action: onToggleRunDestinationMenu
        ))
        if let onOpenCinematic, let onMovieSettings {
            items.append(accountMenuItem(L10n.tr("Animation"), glyph: "\u{E02C}", action: onOpenCinematic))
            items.append(accountMenuItem(L10n.tr("Movie Settings"), glyph: "\u{E8B8}", action: onMovieSettings))
        }
        return ContextMenuButton(items: items, workbenchStyle: true) {
            Text("\u{E5D4}")
                .font(AdaEditorMaterialSymbolFont.font(size: 18))
                .foregroundColor(theme.editorColors.text)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .editorCommandHelp("More Toolbar Actions")
        .accessibilityLabel(L10n.tr("More Toolbar Actions"))
        .accessibilityIdentifier("AdaEditor.Toolbar.More")
    }

    private var runDestinationControls: some View {
        Button(action: onToggleRunDestinationMenu) {
            HStack(spacing: 5) {
                if let destinationSymbol {
                    Text(destinationSymbol).font(AdaEditorMaterialSymbolFont.font(size: 16)).foregroundColor(theme.editorColors.controlInfo)
                }
                Text(destinationName ?? runDestination.rawValue)
                    .lineLimit(1)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(destinationName == nil ? theme.editorColors.blue : theme.editorColors.text)
                Text(isRunDestinationMenuPresented ? "\u{E5CE}" : "\u{E5CF}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .foregroundColor(theme.editorColors.muted)
            }
            .padding(.horizontal, 8)
            .frame(width: destinationName == nil ? metrics.toolbarRunDestinationWidth : (metrics.size.width < 1120 ? 128 : 190), height: compact ? 26 : 28)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .background {
            if !compact {
                RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surfaceElevated)
            }
        }
        .overlay {
            if !compact {
                RoundedRectangleShape(cornerRadius: 8)
                    .stroke(theme.editorColors.border.opacity(0.72), lineWidth: 1)
            }
        }
        .editorCommandHelp("Run Destination", shortcut: EditorWorkspaceShortcut.runDestination.label)
        .disabled(destinationName != nil && !canChangeBuildTarget)
        .accessibilityLabel(destinationName ?? L10n.text("Run Destination"))
        .accessibilityIdentifier("AdaEditor.RunDestination.Button")
    }

    private var runStopControls: some View {
        toolbarGroup {
            if let onDebug {
                toolbarActionButton(
                    title: "Debug Selected Target",
                    identifier: "Debug",
                    shortcut: EditorWorkspaceShortcut.debugTarget.label,
                    symbol: "\u{E868}",
                    color: Color(red: 110 / 255, green: 205 / 255, blue: 126 / 255),
                    action: onDebug
                )
                    .disabled(!isRunEnabled)
                    .opacity(isRunEnabled ? 1 : 0.45)
            }
            toolbarActionButton(
                title: "Run Selected Target",
                identifier: "Run",
                shortcut: EditorWorkspaceShortcut.runTarget.label,
                symbol: "\u{E037}",
                color: Color(red: 110 / 255, green: 205 / 255, blue: 126 / 255),
                action: onRun
            )
                .disabled(!isRunEnabled)
                .opacity(isRunEnabled ? 1 : 0.45)
            toolbarActionButton(
                title: "Stop",
                identifier: "Stop",
                shortcut: EditorWorkspaceShortcut.stopTarget.label,
                symbol: "\u{E047}",
                color: Color(red: 232 / 255, green: 96 / 255, blue: 96 / 255),
                action: onStop
            )
                .disabled(!isStopEnabled)
                .opacity(isStopEnabled ? 1 : 0.45)
        }
    }

    private func toolbarGroup<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        HStack(spacing: 2, content: content)
            .padding(.horizontal, 2)
            .background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated) }
            .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
    }

    private func toolbarActionButton(
        title: String, identifier: String, shortcut: String, symbol: String, color: Color, action: @escaping () -> Void
    ) -> some View {
        EditorSceneToolbarButton(
            title: title,
            symbol: symbol,
            identifier: "AdaEditor.Toolbar.\(identifier)",
            tint: color,
            size: 30,
            emphasized: true,
            shortcut: shortcut,
            action: action
        )
    }
}

extension EditorCloudAccount {
    func openFromToolbar(onAccountSettings: (() -> Void)?) {
        guard Self.supportsSignIn, accountID == nil else {
            onAccountSettings?()
            return
        }
        perform {
            do {
                try await self.signInOnWebsite()
            } catch {
                onAccountSettings?()
                throw error
            }
        }
    }
}

struct EditorRunDestinationMenu: View {
    let selectedDestination: EditorRunDestination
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

    private func stateDetail(_ target: EditorAndroidTarget) -> String {
        if target.serial == nil { return " · " + L10n.tr("Start emulator") }
        if target.state == "device" { return "" }
        return " · " + L10n.tr(target.state == "unauthorized" ? "Unauthorized" : "Offline")
    }

    private var menuWidth: Float { selectedDestination == .android ? 300 : EditorRunDestinationMenuLayout.width }

    @Environment(\.theme) private var theme

    private let deviceRowHeight: Float = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(EditorRunDestination.toolbarDestinations, id: \.self) { destination in
                choice(destination.rawValue, selected: selectedDestination == destination) {
                    onSelect(destination)
                }
                .accessibilityIdentifier("AdaEditor.RunDestination.\(destination.rawValue)")
            }
            if selectedDestination == .android {
                separator
                HStack(spacing: 8) {
                    Text(androidStatus).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                        .lineLimit(3).frame(width: menuWidth - 96, alignment: .leading)
                    Button(action: { onRefreshAndroid?() }) {
                        Text(L10n.text("Refresh")).font(.system(size: 11))
                            .foregroundColor(theme.editorColors.controlInfo)
                            .frame(width: 68, height: 26, alignment: .trailing)
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                }
                .padding(.horizontal, 10)
                .frame(width: menuWidth)
                if !androidTargets.isEmpty {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(androidTargets) { target in
                                let kind = target.kind == .emulator ? L10n.text("Emulator · ") : L10n.text("Device · ")
                                choice(kind + target.name + stateDetail(target), selected: selectedAndroidTargetID == target.id, height: deviceRowHeight) {
                                    onSelectAndroid?(target)
                                }
                                .disabled(!target.isAvailable)
                                .opacity(target.isAvailable ? 1 : 0.6)
                                .accessibilityIdentifier("AdaEditor.Android.Target." + target.id)
                            }
                        }
                    }
                    .frame(width: menuWidth, height: min(Float(androidTargets.count), 5) * deviceRowHeight)
                }
                command("Install APK…", action: onInstallAPK)
                    .accessibilityIdentifier("AdaEditor.Android.InstallAPK")
                    .disabled(!canInstallAPK)
                    .opacity(canInstallAPK ? 1 : 0.55)
                Text(L10n.text("Install on the selected device without building or launching."))
                    .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    .lineLimit(3).padding(.horizontal, 10).frame(width: menuWidth, alignment: .leading)
                separator
                command("OpenXR settings", action: onOpenXRSettings)
                command("Android Settings…", action: onAndroidSettings)
            }
        }
        .padding(4)
        .frame(width: menuWidth + 8)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surfaceElevated))
        .overlay {
            RoundedRectangleShape(cornerRadius: 8)
                .stroke(theme.editorColors.border, lineWidth: 1)
        }
        .accessibilityIdentifier("AdaEditor.RunDestination.Menu")
    }

    private var separator: some View {
        RectangleShape().fill(theme.editorColors.border).frame(width: menuWidth - 12, height: 1)
            .padding(.horizontal, 6).padding(.vertical, 4).allowsHitTesting(false)
    }

    private func choice(_ name: String, selected: Bool, height: Float = EditorRunDestinationMenuLayout.rowHeight,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(name).font(.system(size: 12)).lineLimit(2)
                    .frame(width: menuWidth - 44, alignment: .leading)
                Text(selected ? "\u{E5CA}" : "").font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .frame(width: 16)
            }
            .foregroundColor(theme.editorColors.text).padding(.horizontal, 10)
            .frame(width: menuWidth, height: height)
            .background(RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
                .fill(theme.editorColors.blue.opacity(selected ? 0.26 : 0)))
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
    }

    private func command(_ title: EditorLocalizedMessage, action: (() -> Void)?) -> some View {
        Button(action: { action?() }) {
            Text(L10n.text(title)).font(.system(size: 12)).foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10).frame(width: menuWidth, height: 28, alignment: .leading)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
    }
}

enum EditorRunDestinationMenuLayout {
    static let width: Float = 108
    static let rowHeight: Float = 30
    static let trailingOffset: Float = 92

    static func topOffset(toolbarHeight: Float) -> Float {
        toolbarHeight - 2
    }
}

struct EditorProjectSearchResults: View {
    static let accessibilityIdentifier = "AdaEditor.ProjectSearchResults"

    let items: [EditorProjectSidebarViewModel.Item]
    let width: Float
    let onOpenSearchResult: (EditorProjectSidebarViewModel.Item) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: EditorProjectSearchResultsLayout.rowSpacing) {
            ForEach(items, id: \.id) { item in
                Button(action: { onOpenSearchResult(item) }) {
                    HStack(spacing: 10) {
                        Text(item.title)
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.text)
                        Text(item.relativePath)
                            .font(.system(size: 10))
                            .foregroundColor(theme.editorColors.muted)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(width: width, height: EditorProjectSearchResultsLayout.rowHeight, alignment: .leading)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.SearchResult.\(item.relativePath)")
            }
        }
        .padding(EditorProjectSearchResultsLayout.padding)
        .frame(width: width + 8)
        .background(
            RoundedRectangleShape(cornerRadius: 8)
                .fill(theme.editorColors.surfaceElevated)
        )
        .overlay {
            RoundedRectangleShape(cornerRadius: 8)
                .stroke(theme.editorColors.border, lineWidth: 1)
        }
        .accessibilityIdentifier(Self.accessibilityIdentifier)
    }
}

struct EditorProjectSearchResultsLayout {
    static let rowHeight: Float = 30
    static let rowSpacing: Float = 2
    static let padding: Float = 4

    static func height(itemCount: Int) -> Float {
        let count = Swift.max(0, itemCount)
        let spacingCount = Swift.max(0, count - 1)
        return Float(count) * rowHeight + Float(spacingCount) * rowSpacing + padding * 2
    }

    static func topOffset(toolbarHeight: Float) -> Float {
        toolbarHeight - padding
    }
}

private struct EditorToolbarSearchBarStyle: SearchBarStyle {
    let theme: Theme
    private let cornerRadius: Float = 7

    func makeBody(configuration: Configuration) -> some View {
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            searchContent(configuration)
                .frame(height: 26)
                .background {
                    RoundedRectangleShape(cornerRadius: cornerRadius)
                        .fill(theme.editorColors.surfaceElevated)
                }
                .overlay {
                    RoundedRectangleShape(cornerRadius: cornerRadius)
                        .stroke(theme.editorColors.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
        } else {
            searchContent(configuration)
                .frame(maxHeight: .infinity)
                .glassEffect(.editorToolbarSearch(theme: theme), in: CapsuleShape())
        }
    }

    private func searchContent(_ configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text("\u{E8B6}")
                .font(AdaEditorMaterialSymbolFont.font(size: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 14 : 17))
                .foregroundColor(theme.editorColors.text.opacity(0.88))
                .frame(width: 18, height: 18)

            configuration.label
                .foregroundColor(theme.editorColors.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !configuration.isEmpty {
                Button(action: configuration.clear) {
                    Text("\u{E5CD}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.text.opacity(0.86))
                }
                .accessibilityIdentifier("AdaUI.SearchBar.clearButton")
                .buttonStyle(EditorToolbarSearchBarClearButtonStyle(theme: theme))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity)
    }
}

private struct EditorToolbarSearchBarClearButtonStyle: ButtonStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 24, height: 24)
            .background {
                CircleShape().fill(configuration.state.isHighlighted ? theme.editorColors.surface.opacity(0.72) : .clear)
            }
            .opacity(configuration.state.isHighlighted ? 0.72 : 1.0)
    }
}

extension Glass {
    static func editorToolbarSearch(theme: Theme) -> Glass {
        var glass = Self.regular
        glass.blurRadius = 18
        glass.glassTintStrength = 0.52
        glass.edgeShadowStrength = 0
        glass.tintColor = theme.editorColors.surface.opacity(0.46)
        return glass
    }
}
