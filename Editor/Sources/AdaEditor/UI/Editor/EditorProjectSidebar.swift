@_spi(AdaEngine) import AdaEngine
import Foundation

enum EditorProjectTreeIcon {
    static let chevronRight = "\u{E5CC}"
    static let expandMore = "\u{E5CF}"
    static let unfoldLess = "\u{E5D6}"
    static let unfoldMore = "\u{E5D7}"
    static let folder = "\u{E2C7}"
    static let folderOpen = "\u{E2C8}"
    static let description = "\u{E873}"
    static let code = "\u{E86F}"
    static let article = "\u{EF42}"
    static let image = "\u{E3F4}"
    static let audioFile = "\u{EB82}"
    static let scene = "\u{F720}"
    static let tileSet = "\u{E8F1}"
    static let tileMap = "\u{E55B}"
    static let atlas = "\u{E3B6}"
    static let font = "\u{E167}"
    static let material = "\u{E40A}"
    static let mesh = "\u{E3A5}"
    static let shader = "\u{E65F}"
    static let ui = "\u{E871}"
    static let configuration = "\u{E8B8}"
    static let warning = "\u{E002}"

    static let allSymbols = [
        chevronRight,
        expandMore,
        unfoldLess,
        unfoldMore,
        folder,
        folderOpen,
        description,
        code,
        article,
        image,
        audioFile,
        scene,
        tileSet,
        tileMap,
        atlas,
        font,
        material,
        mesh,
        shader,
        ui,
        configuration,
        warning,
    ]
}

struct EditorProjectSidebar: View {
    let viewModel: EditorProjectSidebarViewModel
    let projectRootItem: EditorProjectSidebarViewModel.Item?
    let onOpenItem: (EditorProjectSidebarViewModel.Item) -> Void
    let onOpenRawItem: (EditorProjectSidebarViewModel.Item) -> Void
    let onNewFile: (EditorNewFileKind?) -> Void
    let onImportAssets: () -> Void
    let onDropFiles: ([URL]) -> Bool
    let onRevealItem: (EditorProjectSidebarViewModel.Item) -> Void
    let onOpenInDefaultApplication: (EditorProjectSidebarViewModel.Item) -> Void
    let onOpenInTerminal: (EditorProjectSidebarViewModel.Item) -> Void
    let onFindInFolder: (EditorProjectSidebarViewModel.Item) -> Void
    let onFindInProjectRoot: () -> Void
    let onCopyPath: (EditorProjectSidebarViewModel.Item, Bool) -> Void
    let onDeleteItem: (EditorProjectSidebarViewModel.Item) -> Void
    var onRevealActiveFile: (() -> Void)?
    var isRevealActiveFileEnabled = false
    var onOpenDependencies: (() -> Void)?

    @State private var rowActions = EditorProjectRowActions()
    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }

    var body: some View {
        rowActions.update(from: self)
        return ZStack(anchor: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: compact ? 4 : 8) {
                    Button(action: {
                        viewModel.toggleDisplayModeMenu()
                    }) {
                        HStack(spacing: 4) {
                            Text(L10n.tr(viewModel.displayMode.title))
                                .font(.system(size: 14, weight: .bold))
                                .lineLimit(1)
                            Text(EditorProjectTreeIcon.expandMore)
                                .font(AdaEditorMaterialSymbolFont.font(size: compact ? 12 : 16))
                        }
                        .foregroundColor(theme.editorColors.text)
                        .frame(height: 24)
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                    .editorCommandHelp("Project Navigator View", anchor: .topLeading)
                    .accessibilityIdentifier("AdaEditor.ProjectTree.DisplayMode.Menu")
                    Spacer()
                    Button(action: { onRevealActiveFile?() }) {
                        EditorProjectTreeLocateIcon()
                            .stroke(theme.editorColors.blue, lineWidth: 1.5)
                            .frame(width: compact ? 14 : 17, height: compact ? 14 : 17)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangleShape(cornerRadius: compact ? 3 : 6).fill(compact ? .clear : theme.editorColors.blue.opacity(0.14)))
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                    .disabled(!isRevealActiveFileEnabled)
                    .contextMenu(workbenchStyle: compact) {
                        Button(L10n.text("Show Active File in Project")) { onRevealActiveFile?() }
                    }
                    .editorCommandHelp("Show Active File in Project")
                    .accessibilityLabel(L10n.tr("Show Active File in Project"))
                    .accessibilityIdentifier("AdaEditor.ProjectTree.RevealActiveFile")
                    Button(action: { viewModel.toggleAllFolders() }) {
                        Text(viewModel.hasExpandedFolders ? EditorProjectTreeIcon.unfoldLess : EditorProjectTreeIcon.unfoldMore)
                            .font(AdaEditorMaterialSymbolFont.font(size: compact ? AdaEngineStyleLayoutSpec.workspaceIconSize : 17))
                            .foregroundColor(theme.editorColors.blue)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangleShape(cornerRadius: compact ? 3 : 6).fill(compact ? .clear : theme.editorColors.blue.opacity(0.14)))
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                    .disabled(!viewModel.hasFolders)
                    .editorCommandHelp(viewModel.hasExpandedFolders ? "Collapse All" : "Expand All")
                    .accessibilityLabel(L10n.tr(viewModel.hasExpandedFolders ? "Collapse All" : "Expand All"))
                    .accessibilityIdentifier("AdaEditor.ProjectTree.ToggleAllFolders")
                    Button(action: {
                        viewModel.isDisplayModeMenuPresented = false
                        onNewFile(nil)
                    }) {
                        Text("\u{E145}")
                            .font(AdaEditorMaterialSymbolFont.font(size: compact ? AdaEngineStyleLayoutSpec.workspaceIconSize : 16))
                            .foregroundColor(theme.editorColors.blue)
                            .frame(width: 26, height: 26)
                            .background(RoundedRectangleShape(cornerRadius: 6).fill(compact ? .clear : theme.editorColors.blue.opacity(0.20)))
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                    .editorCommandHelp("New File")
                    .accessibilityLabel(L10n.tr("New File"))
                    .accessibilityIdentifier("AdaEditor.ProjectTree.NewFile")
                }
                .padding(.horizontal, compact ? 8 : 12)
                .frame(height: AdaEngineStyleLayoutSpec.workspaceHeaderHeight)
                .modifier(EditorWorkspaceHeader())

                ZStack(anchor: .topLeading) {
                    projectTreeBackground

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 0) {
                                if viewModel.displayMode == .targets, viewModel.usesSwiftPM, viewModel.swiftPackage == nil {
                                    Text(viewModel.swiftTargetsFailed
                                         ? L10n.text("SwiftPM targets could not be loaded. See Build Output or switch to Files.")
                                         : L10n.text("Loading SwiftPM targets…"))
                                        .font(.system(size: 11))
                                        .foregroundColor(theme.editorColors.muted)
                                        .padding(8)
                                }
                                EditorProjectTreeRows(model: viewModel, items: viewModel.visibleItems, order: viewModel.displayedItemOrder, rowHeight: rowHeight, onSettled: {
                                    if let id = viewModel.revealedItemID { proxy.scrollTo(id, anchor: .center) }
                                }) { item in
                                    AnyView(EditorProjectTreeSelectionRow(item: item, selection: viewModel.rowSelection(for: item)) { [viewModel, rowActions] current in
                                        EditorProjectItemRow(item: current, viewModel: viewModel, actions: rowActions)
                                    })
                                }
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, compact ? 4 : 8)
                            .padding(.horizontal, compact ? 0 : 8)
                        }
                        .accessibilityIdentifier("AdaEditor.ProjectTree.ScrollView")
                        .onChange(of: rowHeight) { previousHeight, _ in
                            let offset = proxy.scrollOffset().y
                            guard offset > 4 else {
                                return
                            }
                            let topRow = Int((offset - 4) / previousHeight)
                            let items = viewModel.visibleItems
                            if items.indices.contains(topRow) { proxy.scrollTo(items[topRow].id, anchor: .top) }
                        }
                        .onChange(of: viewModel.revealRevision) { _, _ in
                            if let id = viewModel.revealedItemID { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }

            if viewModel.isDisplayModeMenuPresented {
                displayModeMenu
                    .offset(x: 12, y: 30)
                    .zIndex(10)
            }
        }
        .background(
            RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                .fill(theme.editorColors.surfaceElevated)
        )
        .mask(RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner))
        .overlay {
            adaEditorPanelBorder(theme: theme, cornerRadius: metrics.panelsRoundedCorner)
        }
        #if canImport(AppKit) && os(macOS)
            .overlay {
                EditorNativeFileDropTarget(isEnabled: projectRootItem != nil, onDrop: { _, urls in onDropFiles(urls) })
                .nativeRenderingMode(.overlay)
                .allowsHitTesting(false)
            }
        #endif
    }

    private var newFileAction: some View {
        Button(L10n.text("New…")) { onNewFile(nil) }
    }

    private var displayModeMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(EditorProjectSidebarViewModel.DisplayMode.allCases, id: \.rawValue) { displayMode in
                displayModeMenuItem(displayMode)
            }
        }
        .padding(4)
        .frame(width: 164, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: 7).fill(theme.editorColors.surfaceElevated))
        .overlay {
            RoundedRectangleShape(cornerRadius: 7)
                .stroke(theme.editorColors.border, lineWidth: 1)
        }
    }

    private func displayModeMenuItem(_ displayMode: EditorProjectSidebarViewModel.DisplayMode) -> some View {
        let isSelected = viewModel.displayMode == displayMode
        return Button {
            viewModel.selectDisplayMode(displayMode)
        } label: {
            Text(L10n.tr(displayMode.title))
                .font(.system(size: 13))
                .foregroundColor(isSelected ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, 10)
                .frame(width: 156, height: 30, alignment: .leading)
        }
        .buttonStyle(EditorPickerRowButtonStyle(
            theme: theme,
            selectionColor: isSelected ? theme.editorColors.blue.opacity(0.34) : .clear
        ))
        .accessibilityIdentifier("AdaEditor.ProjectTree.DisplayMode.\(displayMode.title)")
    }

    private var projectTreeBackground: some View {
        Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .contextMenu(workbenchStyle: compact, onPresent: {
                if let projectRootItem {
                    viewModel.select(projectRootItem)
                }
            }) {
                newFileAction
                Button(L10n.text("Import Assets")) {
                    onImportAssets()
                }
                Divider()
                if let projectRootItem {
                    Button(L10n.text("Reveal in Finder")) {
                        onRevealItem(projectRootItem)
                    }
                    Button(L10n.text("Open in Terminal")) {
                        onOpenInTerminal(projectRootItem)
                    }
                    Button(L10n.text("Find in Folder...")) {
                        onFindInProjectRoot()
                    }
                    Button(L10n.text("Copy Path")) {
                        onCopyPath(projectRootItem, false)
                    }
                    Divider()
                }
                Button(L10n.text("Expand All")) {
                    viewModel.expandAll()
                }
                Button(L10n.text("Collapse All")) {
                    viewModel.collapseAll()
                }
            }
            .accessibilityIdentifier("AdaEditor.ProjectTree.Background")
    }

    private var rowHeight: Float { compact ? EditorAppearanceSettings.shared.treeSize.rowHeight : 26 }
}

/// Kept by the mounted sidebar. Retained rows must dispatch to the latest owner,
/// without keeping an earlier sidebar (and its document callbacks) alive.
@MainActor
private final class EditorProjectRowActions {
    typealias Item = EditorProjectSidebarViewModel.Item

    var onOpenItem: (Item) -> Void = { _ in }
    var onOpenRawItem: (Item) -> Void = { _ in }
    var onNewFile: (EditorNewFileKind?) -> Void = { _ in }
    var onRevealItem: (Item) -> Void = { _ in }
    var onOpenInDefaultApplication: (Item) -> Void = { _ in }
    var onOpenInTerminal: (Item) -> Void = { _ in }
    var onFindInFolder: (Item) -> Void = { _ in }
    var onCopyPath: (Item, Bool) -> Void = { _, _ in }
    var onDeleteItem: (Item) -> Void = { _ in }
    var onOpenDependencies: (() -> Void)?

    func update(from sidebar: EditorProjectSidebar) {
        onOpenItem = sidebar.onOpenItem
        onOpenRawItem = sidebar.onOpenRawItem
        onNewFile = sidebar.onNewFile
        onRevealItem = sidebar.onRevealItem
        onOpenInDefaultApplication = sidebar.onOpenInDefaultApplication
        onOpenInTerminal = sidebar.onOpenInTerminal
        onFindInFolder = sidebar.onFindInFolder
        onCopyPath = sidebar.onCopyPath
        onDeleteItem = sidebar.onDeleteItem
        onOpenDependencies = sidebar.onOpenDependencies
    }
}

private struct EditorProjectItemRow: View {
    let item: EditorProjectSidebarViewModel.Item
    let viewModel: EditorProjectSidebarViewModel
    let actions: EditorProjectRowActions

    @Environment(\.theme) private var theme
    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }

    var body: some View {
        EditorHoverRow { isHovered in
            projectTreeRowContent(item, isHovered: isHovered)
        }
    }

    @ViewBuilder
    private func projectTreeRowContent(_ item: EditorProjectSidebarViewModel.Item, isHovered: Bool) -> some View {
        let isSwiftTargetFolder = item.isFolder && item.targetPath != nil
        let isDependencyStatus = item.dependency == .status
        let title = isDependencyStatus || item.id == EditorProjectDependenciesTree.rootID ? L10n.tr(item.title) : item.title
        let button = Button(action: {
            if isDependencyStatus {
                actions.onOpenDependencies?()
            } else if isSwiftTargetFolder {
                viewModel.toggleFolder(item)
            } else {
                actions.onOpenItem(item)
            }
        }) {
            HStack(spacing: 6) {
                EditorProjectTreeChevron(expansion: item.isFolder && !viewModel.isCollapsed(item) ? 1 : 0)
                    .stroke(theme.editorColors.muted, lineWidth: 1.5)
                    .frame(width: compact ? 14 : 16, height: compact ? 14 : 18)
                    .opacity(item.isFolder ? 1 : 0)
                    .animation(.easeInOut(duration: Float(EditorProjectTreePresentation.duration)), value: viewModel.isCollapsed(item))
                    .accessibilityIdentifier("AdaEditor.ProjectTree.Disclosure.\(item.navigationPath)")
                if let language = textLanguage(for: item), let image = EditorLanguageLogo.image(for: language) {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: Float(treeIconSize), height: Float(treeIconSize))
                } else {
                    Text(fileIcon(for: item))
                        .font(AdaEditorMaterialSymbolFont.projectFileFont(for: fileIcon(for: item), size: treeIconSize))
                        .foregroundColor(iconColor(for: item))
                        .frame(width: Float(treeIconSize), height: Float(treeIconSize))
                }
                let rowTitle = Text(title)
                    .font(.system(size: compact ? treeSize.textSize : 12, weight: isDependencyStatus ? .regular : .bold))
                    .foregroundColor(isDependencyStatus ? theme.editorColors.controlWarning : theme.editorColors.text)
                    .lineLimit(1)
                if isDependencyStatus {
                    rowTitle.fixedSize(horizontal: true, vertical: false)
                } else {
                    rowTitle
                    Spacer()
                }
                if let state = item.shaderStatus {
                    let current = viewModel.importingShader == item.id ? "Importing…" : (viewModel.failedShader == item.id ? "Failed" : state)
                    Text(L10n.tr(current))
                        .font(.system(size: 11))
                        .foregroundColor(current == "Failed" ? theme.editorColors.danger : theme.editorColors.muted)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 6 + Float(item.level) * (compact ? 13 : 16))
            .padding(.trailing, 6)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
            .background(
                RoundedRectangleShape(cornerRadius: compact ? 0 : 5)
                    .fill(projectTreeRowBackground(for: item, isHovered: isHovered))
            )
            .overlay(anchor: .leading) {
                if compact && item.isActive {
                    RectangleShape().fill(theme.editorColors.blue).frame(width: 2).allowsHitTesting(false)
                }
            }
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("AdaEditor.ProjectTree.\(item.dependency == nil ? item.title : item.id)")
        .contextMenu(workbenchStyle: compact, onPresent: {
            if !isSwiftTargetFolder && !isDependencyStatus { viewModel.select(item) }
        }) {
            if item.dependency != nil {
                if item.isFolder {
                    Button(viewModel.isCollapsed(item) ? L10n.text("Expand") : L10n.text("Collapse")) {
                        actions.onOpenItem(item)
                    }
                } else if !isDependencyStatus {
                    Button(L10n.text("Open")) { actions.onOpenItem(item) }
                }
                if let onOpenDependencies = actions.onOpenDependencies {
                    Button(L10n.text("Project Dependencies"), action: onOpenDependencies)
                }
            } else if isSwiftTargetFolder {
                Button(viewModel.isCollapsed(item) ? L10n.text("Expand") : L10n.text("Collapse")) {
                    viewModel.toggleFolder(item)
                }
            } else {
                Button(L10n.text("New…")) { actions.onNewFile(nil) }
                ContextMenuOption(
                    item.isFolder ? L10n.tr(viewModel.isCollapsed(item) ? "Expand" : "Collapse") : L10n.tr("Open"),
                    symbol: AdaEditorMaterialSymbolFont.menuSymbol(item.isFolder ? "\u{E2C8}" : "\u{E89E}")
                ) { actions.onOpenItem(item) }
                if item.kind == .scene {
                    Button(L10n.text("Open as Raw")) {
                        actions.onOpenRawItem(item)
                    }
                }
                Divider()
                Button(L10n.text("Reveal in Finder")) {
                    actions.onRevealItem(item)
                }
                if !item.isFolder {
                    Button(L10n.text("Open in Default App")) {
                        actions.onOpenInDefaultApplication(item)
                    }
                }
                Button(L10n.text("Open in Terminal")) {
                    actions.onOpenInTerminal(item)
                }
                Button(L10n.text("Find in Folder...")) {
                    actions.onFindInFolder(item)
                }
                Divider()
                Button(L10n.text("Copy Path")) {
                    actions.onCopyPath(item, false)
                }
                Button(L10n.text("Copy Relative Path")) {
                    actions.onCopyPath(item, true)
                }
                if item.isFolder {
                    Divider()
                    Button(L10n.text("Expand All")) {
                        viewModel.expandAll()
                    }
                    Button(L10n.text("Collapse All")) {
                        viewModel.collapseAll()
                    }
                }
                Divider()
                Button(L10n.text("Delete"), role: .destructive) {
                    actions.onDeleteItem(item)
                }
            }
        }
        if item.dependency == nil {
            button.buttonStyle(DefaultButtonStyle())
        } else {
            button.buttonStyle(EditorPickerRowButtonStyle(theme: theme, cornerRadius: compact ? 0 : 5))
        }
    }

    private var treeSize: EditorTreeSize { EditorAppearanceSettings.shared.treeSize }
    private var treeIconSize: Double { compact ? treeSize.iconSize : 18 }
    private var rowHeight: Float { compact ? treeSize.rowHeight : 26 }

    private func projectTreeRowBackground(for item: EditorProjectSidebarViewModel.Item, isHovered: Bool) -> Color {
        if item.isActive {
            return theme.editorColors.blue.opacity(0.22)
        }
        if isHovered {
            return theme.editorColors.blue.opacity(0.12)
        }
        return .clear
    }

    private func fileIcon(for item: EditorProjectSidebarViewModel.Item) -> String {
        if item.dependency == .status {
            return EditorProjectTreeIcon.warning
        }
        if item.isFolder {
            return viewModel.isCollapsed(item) ? EditorProjectTreeIcon.folder : EditorProjectTreeIcon.folderOpen
        }
        return EditorProjectFileAppearance.resolve(for: item).symbol
    }

    private func textLanguage(for item: EditorProjectSidebarViewModel.Item) -> EditorSourceLanguage? {
        guard case let .text(language) = item.kind else {
            return nil
        }
        return language
    }

    private func iconColor(for item: EditorProjectSidebarViewModel.Item) -> Color {
        if item.dependency == .status {
            return theme.editorColors.controlWarning
        }
        return EditorProjectFileAppearance.resolve(for: item).color(in: theme.editorColors)
    }
}
