@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorCenterWorkbench: View {
    let viewModel: EditorWorkbenchViewModel
    let inspectorViewModel: EditorInspectorSidebarViewModel
    let playModeState: EditorPlayModeState
    var trackedScenePlay: EditorTrackedScenePlay?
    let scenePlayRuntime: EditorScenePlayRuntime?
    let sceneResourceRootURL: URL?
    let onPlayScene: (() -> Void)?
    let onStopScene: (() -> Void)?
    let onSceneEntitySelected: (() -> Void)?
    var onSceneInspectorRequested: (() -> Void)?
    let onSourceHover: ((EditorTextDocument, EditorSourceLocation?) -> Void)?
    let onGoToDefinition: ((EditorTextDocument, EditorSourceLocation) -> Void)?
    var onOpenSourceReference: ((EditorSourceReference) -> Void)?
    var onSourceReferenceViewport: ((EditorTextDocument, Range<Int>) -> Void)?
    let onCompletionPosition: ((EditorTextDocument, EditorSourceLocation, String) -> Void)?
    let onCompletionRequest: ((EditorTextDocument, EditorSourceLocation, String) -> Void)?
    let onApplyCompletion: ((EditorCompletionItem, EditorTextDocument) -> Void)?
    let onMoveCompletionSelection: ((EditorTextDocument, Int) -> Bool)?
    let onAcceptCompletion: ((EditorTextDocument) -> Bool)?
    var onAcceptSnippetPlaceholder: ((EditorTextDocument, EditorSourceRange?) -> Bool)?
    let onTextSelection: ((EditorTextDocument, EditorSourceRange?, String?) -> Void)?
    let onChatSelection: ((EditorTextDocument, EditorSourceRange, String) -> Void)?
    let sourceContextMenuItems: ((EditorTextDocument, EditorSourceLocation) -> [TextEditorContextMenuItem])?
    let onSelectDocument: ((String) -> Void)?
    let onRevealDocument: ((EditorWorkbenchDocument) -> Void)?
    let onCopyDocumentPath: ((EditorWorkbenchDocument, Bool) -> Void)?
    let onSelectPreview: ((EditorPreviewDeclaration) -> Void)?
    let onRebuildPreview: (() -> Void)?
    let onHidePreview: (() -> Void)?
    let onShowPreviewBuildOutput: (() -> Void)?
    var debugger: EditorDebugger?
    var showsDocumentTabs = true
    var projectItems: [EditorProjectSidebarViewModel.Item] = []
    var onOpenProjectItem: ((EditorProjectSidebarViewModel.Item) -> Void)?
    var annotationAgent: EditorAgentViewModel?
    var onAnnotationAdded: (() -> Void)?
    var studioTools: EditorStudioToolHost?
    var editor: EditorViewModel?

    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    private var compactChrome: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }
    private var tabSpacing: Float { compactChrome ? 0 : 4 }
    private var tabHeight: Float {
        let height = compactChrome ? AdaEngineStyleLayoutSpec.workspaceHeaderHeight : 26
        return EditorStudioToolsPlatform.usesTouchLayout && studioTools?.pluginLibraries.isEmpty == false ? max(44, height) : height
    }

    private var previewResizeState: EditorPreviewResizeState { viewModel.previewCanvas.settings.split }
    @State private var draggedTabID: String?
    @State private var dropTargetTabID: String?
    @State private var studioToolFocusTarget: String?
    private var filesBrowserPanes: Set<EditorWorkbenchPane> {
        get { viewModel.filesBrowserPanes }
        nonmutating set { viewModel.filesBrowserPanes = newValue }
    }
    @State private var splitResizeState = EditorWorkbenchResizeState()
    @State private var isAssetStoreCloseHovered = false

    var body: some View {
        workbenchContent
            .background(
                RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                    .fill(theme.editorColors.surfaceElevated)
            )
            .modifier(EditorPanelClip(cornerRadius: metrics.panelsRoundedCorner))
            .overlay {
                adaEditorPanelBorder(theme: theme, cornerRadius: metrics.panelsRoundedCorner)
            }
            .onChange(of: viewModel.activeDocumentID) { _, id in
                if !id.isEmpty {
                    filesBrowserPanes.remove(viewModel.pane(for: id))
                    if viewModel.pane(for: id) == .primary {
                        studioTools?.showsPluginWorkbench = false
                        editor?.activeStudioToolTab = nil
                    }
                }
            }
            .onChange(of: studioTools?.showsPluginWorkbench) { _, active in
                if active == true {
                    editor?.activeStudioToolTab = nil
                    filesBrowserPanes.remove(.primary)
                    viewModel.deselectAssetStore()
                }
            }
            .onChange(of: editor?.activeStudioToolTab) { _, launcher in
                if launcher != nil {
                    filesBrowserPanes.remove(.primary)
                    viewModel.deselectAssetStore()
                }
            }
            .onChange(of: playModeState) { _, state in
                if state != .editing { viewModel.clearRetainedScenePresentations() }
            }
    }
}

extension EditorCenterWorkbench {
    @ViewBuilder
    private var workbenchContent: some View {
        if viewModel.isSplit {
            GeometryReader { geometry in
                EditorWorkbenchPanelsLayout(state: splitResizeState, dividerWidth: AdaEngineStyleLayoutSpec.workspaceDividerSize) {
                    documentPane(.primary)
                    documentPane(.secondary)
                    splitResizeHandle(availableWidth: geometry.size.width)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        } else {
            documentPane(.primary)
        }
    }

    private func documentPane(_ pane: EditorWorkbenchPane) -> some View {
        VStack(spacing: 0) {
            if pane == .primary, playModeState.isPlaying, let agent = annotationAgent, let record = agent.activeGuidedPlay {
                EditorAgentGuidedPlayPanel(record: record, presentation: agent.workflowPresentation)
            }
            if showsDocumentTabs {
                editorTabs(in: pane)
                    .frame(height: max(AdaEngineStyleLayoutSpec.workspaceHeaderHeight, tabHeight + (compactChrome ? 0 : 8)))
                    .overlay(anchor: .bottomLeading) {
                        RectangleShape()
                            .fill(viewModel.focusedPane == pane ? theme.editorColors.blue : theme.editorColors.border)
                            .frame(height: viewModel.isSplit ? 2 : 0)
                            .allowsHitTesting(false)
                    }
            }
            paneContent(in: pane)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .layoutPriority(100)
                .onPrimaryInteraction { focusDocumentPane(pane) }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .overlay(anchor: .topTrailing) {
            if pane == .primary, isAssetStoreCloseHovered, viewModel.assetStoreBrowseState != nil {
                Text(L10n.text("Close Ada Asset Store tab"))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
                    .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 5) }
                    .offset(x: -8, y: max(AdaEngineStyleLayoutSpec.workspaceHeaderHeight, tabHeight + (compactChrome ? 0 : 8)) + 4)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("studio.asset-store.tab.close.tooltip")
            }
        }
        .accessibilityIdentifier("AdaEditor.Workbench.Pane.\(pane.rawValue)")
    }

    @ViewBuilder
    private func paneContent(in pane: EditorWorkbenchPane) -> some View {
        if pane == .primary, let editor, let launcher = editor.activeStudioToolTab, editor.studioToolLaunchers.contains(launcher) {
            EditorStudioToolDestinationView(model: editor, launcher: launcher)
                .id(launcher.id)
        } else if pane == .primary, viewModel.isAssetStoreSelected, let browseState = viewModel.assetStoreBrowseState {
            EditorAssetStoreGallery(browseState: browseState, toolsHost: studioTools)
        } else if pane == .primary, let studioTools, studioTools.showsPluginWorkbench, let library = studioTools.activePluginLibrary {
            EditorStudioPluginWorkbench(host: studioTools, library: library)
                .id(ObjectIdentifier(library))
        } else {
            activeDocumentView(in: pane)
        }
    }

    private func focusDocumentPane(_ pane: EditorWorkbenchPane) {
        if pane == .primary, viewModel.isAssetStoreSelected {
            viewModel.openAssetStore()
            return
        }
        if pane == .primary, studioTools?.showsPluginWorkbench == true || editor?.activeStudioToolTab != nil {
            viewModel.focusedPane = pane
            return
        }
        guard let document = viewModel.selectedDocument(in: pane) else {
            viewModel.focusPane(pane)
            return
        }
        guard document.id != viewModel.activeDocumentID else {
            viewModel.focusedPane = pane
            return
        }
        onSelectDocument?(document.id) ?? viewModel.selectDocument(id: document.id)
    }

    private func splitResizeHandle(availableWidth: Float) -> some View {
        EditorResizeHandle(
            axis: .horizontal,
            onResize: {
                splitResizeState.resize(
                    translation: $0.width,
                    availableWidth: availableWidth,
                    dividerWidth: AdaEngineStyleLayoutSpec.workspaceDividerSize
                )
            },
            onResizeEnded: { splitResizeState.endDrag() },
            showsDivider: true
        )
        .accessibilityIdentifier("AdaEditor.Workbench.Split.Resize")
    }

    private func editorTabs(in pane: EditorWorkbenchPane) -> some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: tabSpacing) {
                    #if !os(macOS) && !os(Windows) && !os(Linux)
                        filesTab(in: pane)
                    #endif
                    ForEach(viewModel.documents(in: pane), id: \.id) { document in
                        editorTab(
                            document,
                            active: !filesBrowserPanes.contains(pane) && document.id == viewModel.selectedDocument(in: pane)?.id
                                && (pane != .primary || (!viewModel.isAssetStoreSelected && studioTools?.showsPluginWorkbench != true && editor?.activeStudioToolTab == nil))
                        )
                    }
                    #if os(macOS) || os(Windows)
                        if pane == .primary, viewModel.assetStoreBrowseState != nil {
                            assetStoreTab
                        }
                    #endif
                    if pane == .primary, let studioTools {
                        ForEach(studioTools.legacyLibraryIDs, id: \.self) { id in
                            let isSelected = studioTools.showsPluginWorkbench && studioTools.selectedPluginWorkbenchID == id
                            Button {
                                viewModel.focusedPane = .primary
                                studioTools.openPluginWorkbench(id)
                            } label: {
                                Text(studioTools.workbenchTitle(id))
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .frame(minWidth: EditorStudioToolsPlatform.usesTouchLayout ? 44 : 0, minHeight: tabHeight, maxHeight: tabHeight)
                            }
                            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                            .modifier(EditorWorkspaceTabChrome(isSelected: isSelected, isDropTarget: false))
                            .accessibilityIdentifier("studio.plugin-workbench.tab." + id)
                        }
                    }
                    if pane == .primary, let editor {
                        ForEach(editor.studioToolTabs) { launcher in
                            studioToolTab(launcher, editor: editor)
                        }
                        ForEach(editor.studioToolLaunchers.filter { $0.placement == .workspace }) { launcher in
                            EditorStudioWorkspaceLauncher(
                                launcher: launcher,
                                size: tabHeight,
                                shouldFocus: studioToolFocusTarget == launcher.id,
                                action: { editor.openStudioTool(launcher) },
                                onFocus: { studioToolFocusTarget = nil }
                            )
                        }
                    }
                }
                .padding(.horizontal, compactChrome ? 0 : 8)
                .padding(.vertical, compactChrome ? 0 : 4)
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            if viewModel.isSplit {
                Button(L10n.text("Merge")) { viewModel.mergePanes() }
                    .buttonStyle(DefaultButtonStyle())
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .padding(.horizontal, 8)
                    .accessibilityIdentifier("AdaEditor.Workbench.Split.Merge.\(pane.rawValue)")
            } else if let document = viewModel.selectedDocument(in: pane) {
                Button(action: { viewModel.splitDocument(id: document.id) }) {
                    Text("\u{E949}")
                        .font(AdaEditorMaterialSymbolFont.font(size: compactChrome ? AdaEngineStyleLayoutSpec.workspaceIconSize : 18))
                        .frame(width: compactChrome ? 26 : 30, height: compactChrome ? 26 : 30)
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                .foregroundColor(theme.editorColors.blue)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("AdaEditor.Workbench.Split")
            }
        }
        .background(compactChrome ? theme.editorColors.surface : theme.editorColors.surfaceElevated)
    }

    private func studioToolTab(_ launcher: EditorStudioToolLauncher, editor: EditorViewModel) -> some View {
        let isSelected = editor.activeStudioToolTab?.matchesDestination(of: launcher) == true
        return HStack(spacing: 0) {
            Button {
                editor.openStudioTool(launcher)
            } label: {
                Text(launcher.title).font(.system(size: 12)).lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: 180, maxHeight: tabHeight)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            Button {
                editor.studioToolTabs.removeAll { $0.matchesDestination(of: launcher) }
                if isSelected {
                    editor.activeStudioToolTab = nil
                    viewModel.focusedPane = viewModel.pane(for: viewModel.activeDocumentID)
                }
                studioToolFocusTarget = launcher.id
            } label: {
                Text("\u{E5CD}").font(AdaEditorMaterialSymbolFont.font(size: 14)).frame(width: 24, height: tabHeight)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .accessibilityLabel(L10n.tr("Close") + " " + launcher.title)
        }
        .frame(height: tabHeight)
        .modifier(EditorWorkspaceTabChrome(isSelected: isSelected, isDropTarget: false))
        .accessibilityIdentifier("studio.tool.workspace.tab." + launcher.id)
    }

    private var assetStoreTab: some View {
        let isSelected = viewModel.isAssetStoreSelected
        let closeTitle = L10n.text("Close Ada Asset Store tab")
        return HStack(spacing: 0) {
            Button {
                editor?.activeStudioToolTab = nil
                studioTools?.showsPluginWorkbench = false
                viewModel.openAssetStore()
            } label: {
                Text(L10n.text("Ada Asset Store"))
                    .font(.system(size: 12))
                    .foregroundColor(isSelected ? theme.editorColors.text : theme.editorColors.muted)
                    .lineLimit(1)
                    .padding(.horizontal, compactChrome ? 6 : 10)
                    .frame(height: tabHeight)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: compactChrome ? 0 : 5))
            .accessibilityIdentifier("studio.asset-store.tab")

            Button {
                isAssetStoreCloseHovered = false
                viewModel.closeAssetStore()
            } label: {
                Text("\u{E5CD}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 12))
                    .foregroundColor(isSelected ? theme.editorColors.text.opacity(0.75) : theme.editorColors.muted.opacity(0.70))
                    .frame(width: compactChrome ? 24 : 18, height: compactChrome ? 24 : 18)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(isSelected && !compactChrome ? theme.editorColors.surface.opacity(0.62) : .clear))
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .accessibilityLabel(closeTitle)
            .accessibilityIdentifier("studio.asset-store.tab.close")
            .onHover { isAssetStoreCloseHovered = $0 }
            .onDisappear { isAssetStoreCloseHovered = false }
            .padding(.trailing, 6)
        }
        .frame(height: tabHeight)
        .modifier(EditorWorkspaceTabChrome(isSelected: isSelected, isDropTarget: false))
    }

    #if !os(macOS) && !os(Windows) && !os(Linux)
        private func filesTab(in pane: EditorWorkbenchPane) -> some View {
            Button {
                if pane == .primary {
                    studioTools?.showsPluginWorkbench = false
                    viewModel.deselectAssetStore()
                }
                viewModel.focusPane(pane)
                filesBrowserPanes.insert(pane)
            } label: {
                HStack(spacing: 7) {
                    Text("\u{E2C7}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 14))
                        .foregroundColor(theme.editorColors.blue)
                    Text(L10n.text("Files"))
                        .font(.system(size: 12))
                        .foregroundColor(filesBrowserPanes.contains(pane) ? theme.editorColors.text : theme.editorColors.muted)
                }
                .padding(.horizontal, 10)
                .frame(minWidth: EditorStudioToolsPlatform.usesTouchLayout ? 44 : 0, minHeight: tabHeight, maxHeight: tabHeight)
            }
            .buttonStyle(DefaultButtonStyle())
            .background(
                RoundedRectangleShape(cornerRadius: 5)
                    .fill(filesBrowserPanes.contains(pane) ? theme.editorColors.surface : theme.editorColors.surfaceElevated)
            )
            .overlay {
                RoundedRectangleShape(cornerRadius: 5)
                    .stroke(
                        filesBrowserPanes.contains(pane) ? theme.editorColors.blue.opacity(0.72) : theme.editorColors.border.opacity(0.52),
                        lineWidth: 1
                    )
            }
            .accessibilityIdentifier(pane == .primary ? "AdaEditor.Tab.Files" : "AdaEditor.Tab.Files.secondary")
        }

    #endif

    private func editorTab(_ document: EditorWorkbenchDocument, active: Bool) -> some View {
        HStack(spacing: 0) {
            Button(action: {
                if draggedTabID == document.id {
                    draggedTabID = nil
                    return
                }
                filesBrowserPanes.remove(viewModel.pane(for: document.id))
                if viewModel.pane(for: document.id) == .primary {
                    editor?.activeStudioToolTab = nil
                    studioTools?.showsPluginWorkbench = false
                }
                onSelectDocument?(document.id) ?? viewModel.selectDocument(id: document.id)
            }) {
                HStack(spacing: 7) {
                    if let language = textLanguage(for: document), let image = EditorLanguageLogo.image(for: language) {
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(width: 14, height: 14)
                    } else {
                        Text(tabIcon(for: document))
                            .font(AdaEditorMaterialSymbolFont.font(size: 14))
                            .foregroundColor(tabIconColor(for: document))
                    }
                    EditorWorkbenchTabTitle(title: document.title, saveState: viewModel.saveState(for: document.id))
                        .font(.system(size: 12))
                        .foregroundColor(active ? theme.editorColors.text : theme.editorColors.muted)
                        .lineLimit(1)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compactChrome ? 6 : 10)
                .frame(height: tabHeight)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: compactChrome ? 0 : 5))
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: tabHeight, maxHeight: tabHeight)
            .accessibilityIdentifier("AdaEditor.Tab.Select.\(document.id)")
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        draggedTabID = document.id
                        dropTargetTabID = tabDropTarget(for: document.id, translationX: value.translation.width)
                    }
                    .onEnded { value in
                        let targetID = tabDropTarget(for: document.id, translationX: value.translation.width)
                        dropTargetTabID = nil
                        // The button receives this same release after the gesture.
                        // Clear the drag flag on the next turn if its action was not invoked.
                        Task { @MainActor in
                            if draggedTabID == document.id {
                                draggedTabID = nil
                            }
                        }
                        guard
                            let targetID,
                            let targetIndex = viewModel.openDocuments.firstIndex(where: { $0.id == targetID })
                        else {
                            return
                        }
                        viewModel.moveDocument(id: document.id, toIndex: targetIndex)
                    }
            )

            Button(action: { viewModel.closeDocument(id: document.id) }) {
                Text("\u{E5CD}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 12))
                    .foregroundColor(active ? theme.editorColors.text.opacity(0.75) : theme.editorColors.muted.opacity(0.70))
                    .frame(width: compactChrome ? 24 : 18, height: compactChrome ? 24 : 18)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(active && !compactChrome ? theme.editorColors.surface.opacity(0.62) : Color.clear))
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
            .padding(.trailing, 6)
            .accessibilityIdentifier("AdaEditor.Tab.Close.\(document.id)")
        }
        .frame(width: editorTabWidth(document), height: tabHeight)
        .modifier(EditorWorkspaceTabChrome(isSelected: active, isDropTarget: dropTargetTabID == document.id))
        .opacity(draggedTabID == document.id ? 0.7 : 1)
        .onMiddleClick {
            viewModel.closeDocument(id: document.id)
        }
        .contextMenu {
            Button(viewModel.pane(for: document.id) == .secondary ? L10n.text("Move to Left Group") : L10n.text("Split Right")) {
                filesBrowserPanes.remove(.secondary)
                if viewModel.pane(for: document.id) == .secondary {
                    viewModel.moveDocument(id: document.id, to: .primary)
                } else {
                    viewModel.splitDocument(id: document.id)
                }
            }
            if viewModel.isSplit {
                Button(L10n.text("Merge Editor Groups")) { viewModel.mergePanes() }
            }
            Divider()
            Button(L10n.text("Close")) {
                viewModel.closeDocument(id: document.id)
            }
            if viewModel.documents(in: viewModel.pane(for: document.id)).count > 1 {
                Button(L10n.text("Close Others")) {
                    viewModel.closeOtherDocuments(keeping: document.id)
                }
            }
            if let index = viewModel.documents(in: viewModel.pane(for: document.id)).firstIndex(where: { $0.id == document.id }), index > 0 {
                Button(L10n.text("Close Left")) {
                    viewModel.closeDocumentsToLeft(of: document.id)
                }
            }
            if let index = viewModel.documents(in: viewModel.pane(for: document.id)).firstIndex(where: { $0.id == document.id }),
                index < viewModel.documents(in: viewModel.pane(for: document.id)).count - 1 {
                Button(L10n.text("Close Right")) {
                    viewModel.closeDocumentsToRight(of: document.id)
                }
            }
            Divider()
            Button(L10n.text("Close Clean")) {
                viewModel.closeCleanDocuments()
            }
            Button(L10n.text("Close All")) {
                viewModel.closeAllDocuments()
            }
            if document.absolutePath != nil {
                Divider()
                Button(L10n.text("Copy Path")) {
                    onCopyDocumentPath?(document, false)
                }
                Button(L10n.text("Copy Relative Path")) {
                    onCopyDocumentPath?(document, true)
                }
                Divider()
                Button(L10n.text("Reveal in Finder")) {
                    onRevealDocument?(document)
                }
            }
        }
        .accessibilityIdentifier("AdaEditor.Tab.\(document.title)")
    }

    private func editorTabWidth(_ document: EditorWorkbenchDocument) -> Float {
        // Room for the dirty marker is always reserved: the width does not observe the saved state.
        max(124, min(220, Float(document.title.count + 2) * 7 + 64))
    }

    private func tabDropTarget(for documentID: String, translationX: Float) -> String? {
        let documents = viewModel.documents(in: viewModel.pane(for: documentID))
        guard let sourceIndex = documents.firstIndex(where: { $0.id == documentID }) else {
            return nil
        }

        var centers: [Float] = []
        var x: Float = 0
        for document in documents {
            let width = editorTabWidth(document)
            centers.append(x + width / 2)
            x += width + tabSpacing
        }

        let draggedCenter = centers[sourceIndex] + translationX
        let targetIndex = centers.indices.min { abs(centers[$0] - draggedCenter) < abs(centers[$1] - draggedCenter) } ?? sourceIndex
        return targetIndex == sourceIndex ? nil : documents[targetIndex].id
    }

    private func tabIcon(for document: EditorWorkbenchDocument) -> String {
        switch document {
        case .git:
            return "\u{E86F}"
        case .ui:
            return "\u{E871}"
        case .scene:
            return "\u{E8F1}"
        case .text(let document):
            return document.language == .swift ? "\u{E86F}" : "\u{E873}"
        case .asset(let document):
            switch document.kind {
            case .shaderGraph:
                return EditorProjectFileAppearance.shaderGraph.symbol
            case .canvas:
                return EditorProjectFileAppearance.canvas.symbol
            case .particleEffect, .spriteAnimation, .animationLibrary, .animationModifiers, .animationRig, .atlas,
                .tileSource,
                .tileMap:
                return "\u{E8F1}"
            case .image:
                return "\u{E3F4}"
            case .model3D, .spine2D:
                return EditorProjectTreeIcon.mesh
            case .audio:
                return "\u{EB82}"
            case .generic:
                return "\u{E8F0}"
            }
        }
    }

    private func textLanguage(for document: EditorWorkbenchDocument) -> EditorSourceLanguage? {
        guard case .text(let document) = document else {
            return nil
        }
        return document.language
    }

    private func tabIconColor(for document: EditorWorkbenchDocument) -> Color {
        switch document {
        case .git:
            return theme.editorColors.blue
        case .ui:
            return theme.editorColors.blue
        case .scene:
            return theme.editorColors.purple
        case .text:
            return theme.editorColors.blue
        case .asset(let document):
            switch document.kind {
            case .shaderGraph:
                return EditorProjectFileAppearance.shaderGraph.color(in: theme.editorColors)
            case .canvas:
                return EditorProjectFileAppearance.canvas.color(in: theme.editorColors)
            case .particleEffect, .spriteAnimation, .animationLibrary, .animationModifiers, .animationRig, .atlas,
                .tileSource,
                .tileMap:
                return theme.editorColors.blue
            case .image:
                return theme.editorColors.blue
            case .model3D, .spine2D:
                return theme.editorColors.purple
            case .audio:
                return theme.editorColors.purple
            case .generic:
                return theme.editorColors.muted
            }
        }
    }

    @ViewBuilder
    private func activeDocumentView(in pane: EditorWorkbenchPane) -> some View {
        let document = viewModel.selectedDocument(in: pane)
        let scene = sceneForPresentation(in: pane)
        let isSceneActive = scene != nil && !filesBrowserPanes.contains(pane) && scene?.id == document?.id
        ZStack {
            if let scene {
                sceneDocumentEditor(document: scene, isActive: isSceneActive)
                    .opacity(isSceneActive ? 1 : 0)
                    .allowsHitTesting(isSceneActive)
                    .disabled(!isSceneActive)
            }
            if filesBrowserPanes.contains(pane) {
                EditorFilesBrowserTab(items: projectItems) { item in
                    filesBrowserPanes.remove(pane)
                    onOpenProjectItem?(item)
                }
            } else if !isSceneActive {
                switch document {
                case .git(let document):
                    EditorGitDiffView(document: document, workbench: viewModel)
                case .scene:
                    EmptyView()
                case .ui(let document):
                    EditorUISceneEditor(
                        model: viewModel.uiSceneModel(for: document, resourceRoot: sceneResourceRootURL, bindingCatalog: inspectorViewModel.scriptableObjectCatalog),
                        colorPalette: viewModel.codeColorPalette
                    )
                case .text(let document):
                    textDocumentEditor(document: document)
                case .asset(let document):
                    assetPreview(document: document)
                case nil:
                    emptyWorkbench
                }
            }
        }
    }

    private func sceneForPresentation(in pane: EditorWorkbenchPane) -> EditorSceneDocument? {
        if !filesBrowserPanes.contains(pane), case let .scene(scene)? = viewModel.selectedDocument(in: pane) {
            return scene
        }
        guard playModeState == .editing else {
            return nil
        }
        return viewModel.retainedSceneDocument(in: pane)
    }

    @ViewBuilder
    private func assetPreview(document: EditorAssetDocument) -> some View {
        switch document.kind {
        case .animationLibrary, .animationModifiers, .animationRig:
            EditorAnimationLibraryAssetEditor(document: document, workbench: viewModel).id(document.id)
        case .canvas:
            let service = editor?.projectURL.map { EditorCanvasGenerationService(projectURL: $0) }
            let agent = editor?.agent
            let selector = agent?.currentSessionConfiguration.selectors.first { $0.category == .model }
            EditorCanvasBoardView(
                model: viewModel.canvasDocument(for: document),
                projectItems: projectItems,
                onImportAssets: editor.map { editor in { editor.importAssets(from: $0) } },
                onOpenAsset: { path, url, kind in
                    if kind != .video,
                       let item = (editor?.projectSidebar.items ?? projectItems).first(where: { $0.relativePath == path }),
                       let onOpenProjectItem {
                        onOpenProjectItem(item)
                    } else if kind == .video {
                        _ = EditorPlatformFileActions.openInDefaultApplication(url)
                    }
                },
                author: service.flatMap { service in
                    agent.map { agent in
                        { @MainActor @Sendable input in try await service.author(input, using: agent) }
                    }
                },
                modelOptions: selector?.choices ?? [],
                currentModelName: selector?.currentChoice?.name ?? "Codex",
                modelIssue: agent.flatMap { agent in service?.modelIssue(using: agent) },
                imageRoute: service.flatMap { service in
                    agent.map { agent in { try await service.imageRoute(using: agent) } }
                },
                imageRun: service.flatMap { service in
                    agent.map { agent in
                        { @MainActor @Sendable input in try await service.generateImage(input, using: agent) }
                    }
                },
                resourceRoot: editor?.projectAssetsURL,
                onGeneratedAsset: { _ in editor?.refreshProjectFiles(logsRefresh: false) },
                onPreviewScene: { yaml in
                    guard let editor, let model = try? EditorSceneModel.decode(from: yaml) else {
                        return
                    }
                    let preview = EditorSceneDocument(
                        id: "canvas-draft:\(model.scene.id)",
                        title: L10n.tr("Canvas Scene Draft"),
                        relativePath: "Canvas Scene Draft.ascn",
                        content: yaml,
                        isReadOnly: true,
                        sceneModel: model,
                        isDirty: false,
                        loadSummary: .init(entityCount: model.entities.count, warnings: [])
                    )
                    editor.workbench.open(.scene(preview))
                    editor.selectWorkbenchDocument(id: preview.id)
                }
            )
            .id(document.id)
        case .shaderGraph:
            EditorShaderGraphEditor(
                model: viewModel.shaderGraphModel(for: document),
                modelDocuments: viewModel.openDocuments.compactMap {
                    if case .asset(let asset) = $0, asset.kind == .model3D {
                        return asset
                    }
                    return nil
                },
                workbench: viewModel
            ).id(document.id)
        case .particleEffect:
            EditorParticleEffectAssetEditor(document: document, model: viewModel.particleEffectModel(for: document), workbench: viewModel)
                .id(document.id)
        case .spriteAnimation:
            EditorSpriteAnimationAssetEditor(document: document, model: viewModel.spriteAnimationModel(for: document), workbench: viewModel)
                .id(document.id)
        case .spine2D:
            EditorSpineAssetPreview(document: document, workbench: viewModel).id(document.id)
        case .model3D:
            EditorModelAssetPreview(document: document, workbench: viewModel)
                .id(document.id)
        case .tileSource:
            EditorTileSourceAssetEditor(document: document, model: viewModel.tileSourceModel(for: document))
                .id(document.id)
        case .tileMap:
            EditorTileMapAssetEditor(document: document, model: viewModel.tileMapModel(for: document))
                .id(document.id)
        case .atlas:
            EditorTextureAtlasAssetEditor(document: document)
        case .image:
            EditorImageAssetPreview(document: document, model: viewModel.textureSettingsModel(for: document))
                .id(document.id)
        case .audio:
            EditorAudioAssetPreview(document: document)
                .id(document.id)
        case .generic:
            assetMetadataPreview(document: document)
        }
    }

    private func assetMetadataPreview(document: EditorAssetDocument) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            assetPreviewHeader(document: document)
            VStack(alignment: .leading, spacing: 10) {
                assetMetadataRow("Kind", document.kind == .audio ? "Audio" : "Asset")
                assetMetadataRow("Path", document.relativePath)
                if let assetReference = document.assetReference {
                    assetMetadataRow("Reference", assetReference)
                }
                assetMetadataRow("Extension", document.fileExtension.isEmpty ? "none" : document.fileExtension)
                if let byteCount = document.byteCount {
                    assetMetadataRow("Size", ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file))
                }
                if let modifiedAt = document.modifiedAt {
                    assetMetadataRow("Modified", modifiedAt.formatted(date: .abbreviated, time: .shortened))
                }
                if let errorMessage = document.errorMessage {
                    assetMetadataRow("Preview", errorMessage)
                }
            }
            .padding(14)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface))
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.editorColors.background)
    }

    private func assetPreviewHeader(document: EditorAssetDocument) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(document.title)
                .font(.system(size: 15))
                .foregroundColor(theme.editorColors.text)
            Text(document.assetReference ?? document.relativePath)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
        }
    }

    private func assetMetadataRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(L10n.tr(label))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .frame(width: 76, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.text)
                .lineLimit(3)
            Spacer()
        }
    }

    @ViewBuilder
    private func textDocumentEditor(document: EditorTextDocument) -> some View {
        switch document.id == viewModel.activeDocumentID ? viewModel.previewStatus : .hidden {
        case .hidden:
            codeFileView(document: document)
        default:
            switch viewModel.previewCanvas.placement {
            case .detached:
                codeFileView(document: document)
            case .expanded:
                previewPanel
            case .inline:
                GeometryReader { geometry in
                    EditorPreviewPanelsLayout(state: previewResizeState) {
                        codeFileView(document: document)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        previewPanel
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        previewResizeHandle(availableWidth: geometry.size.width)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .leading)
                }
            }
        }
    }

    private var previewPanel: some View {
        EditorPreviewPanel(
            workbench: viewModel,
            onSelectPreview: { onSelectPreview?($0) },
            onRebuild: { onRebuildPreview?() },
            onHide: { onHidePreview?() },
            onShowBuildOutput: { onShowPreviewBuildOutput?() }
        )
    }

    private func previewResizeHandle(availableWidth: Float) -> some View {
        EditorResizeHandle(
            axis: .horizontal,
            onResize: { previewResizeState.resize(translation: $0.width, availableWidth: availableWidth) },
            onResizeEnded: { previewResizeState.endDrag() },
            showsDivider: true
        )
    }

    private func codeFileView(document: EditorTextDocument) -> some View {
        let session = EditorSessionController.shared
        let sharedFile = session.sharesHostText(path: document.relativePath, workbench: viewModel)
        let draftPath = document.absolutePath
        let pendingDrafts = draftPath.flatMap { session.hostTextDrafts[$0] } ?? []
        return EditorCodeFileView(
            document: sharedCodeDocument(document, session: session, sharedFile: sharedFile),
            text: viewModel.textDocumentBinding(documentID: document.id),
            fontSize: viewModel.codeFontSize,
            fontFamily: viewModel.codeFontFamily,
            fontWeight: viewModel.codeFontWeight,
            keywordFontWeight: viewModel.keywordFontWeight,
            colorPalette: viewModel.codeColorPalette,
            onSourceHover: onSourceHover,
            onGoToDefinition: onGoToDefinition,
            onOpenSourceReference: onOpenSourceReference,
            onSourceReferenceViewport: onSourceReferenceViewport,
            onCompletionPosition: onCompletionPosition,
            onCompletionRequest: onCompletionRequest,
            onApplyCompletion: onApplyCompletion,
            onMoveCompletionSelection: onMoveCompletionSelection,
            onAcceptCompletion: onAcceptCompletion,
            onAcceptSnippetPlaceholder: onAcceptSnippetPlaceholder,
            onTextSelection: onTextSelection,
            onChatSelection: onChatSelection,
            sourceContextMenuItems: sourceContextMenuItems,
            onFileSearchQueryChange: { documentID, query in
                viewModel.updateFileSearchQuery(documentID: documentID, query: query)
            },
            onMoveFileSearchSelection: { documentID, delta in
                viewModel.moveFileSearchSelection(documentID: documentID, delta: delta)
            },
            onDismissFileSearch: { documentID in
                viewModel.dismissFileSearch(documentID: documentID)
            },
            debugger: debugger,
            sessionEditText: sharedFile ? { base, replacements in
                session.editHostText(
                    document,
                    in: viewModel,
                    base: base,
                    changes: replacements.map { .init(from: $0.range.lowerBound, to: $0.range.upperBound, insert: $0.text) }
                )
            } : nil,
            sessionUndoText: sharedFile ? { undo in
                session.undoHostText(path: document.relativePath, workbench: viewModel, undo: undo) != nil
            } : nil,
            sessionDrafts: pendingDrafts,
            sessionDismissDrafts: {
                if let draftPath { session.dismissHostTextDrafts(path: draftPath) }
            }
        )
    }

    private func sharedCodeDocument(
        _ document: EditorTextDocument, session: EditorSessionController, sharedFile: Bool
    ) -> EditorTextDocument {
        guard sharedFile, session.sharedTextLocked(path: document.relativePath, workbench: viewModel) else {
            return document
        }
        var locked = document
        locked.isReadOnly = true
        locked.statusMessage = L10n.tr("An agent is editing this file. You can edit other files.")
        return locked
    }

    private var emptyWorkbench: some View {
        ZStack {
            // Match the surrounding project and inspector surfaces when no editor is open.
            theme.editorColors.surfaceElevated
            Text(L10n.text("No file selected"))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sceneDocumentEditor(document: EditorSceneDocument, isActive: Bool = true) -> some View {
        EditorSceneDocumentEditor(
            document: document,
            workbench: viewModel,
            resourceRootURL: sceneResourceRootURL,
            projectRootURL: editor?.projectURL,
            uiCatalog: viewModel.uiCatalog,
            inspectorViewModel: inspectorViewModel,
            playModeState: playModeState,
            trackedScenePlay: trackedScenePlay,
            playRuntime: scenePlayRuntime,
            onEntitySelected: onSceneEntitySelected,
            onSceneInspectorRequested: onSceneInspectorRequested,
            onPlay: onPlayScene,
            onStop: onStopScene,
            annotationAgent: annotationAgent,
            onAnnotationAdded: onAnnotationAdded,
            isActive: isActive
        )
        .id("\(document.id).tilemap-\(viewModel.tileMapResourceRevision)")
        .accessibilityIdentifier("AdaEditor.SceneDocument.\(document.title)")
    }
}

private struct EditorPreviewPanel: View {
    let workbench: EditorWorkbenchViewModel
    private var canvas: EditorPreviewCanvas { workbench.previewCanvas }
    private var status: EditorPreviewStatus { workbench.previewStatus }
    private var selectedPreviewID: String? { workbench.selectedPreviewID }
    private var retainedPreviewView: UIView? { workbench.loadedPreview?.view }
    let onSelectPreview: (EditorPreviewDeclaration) -> Void
    let onRebuild: () -> Void
    let onHide: () -> Void
    let onShowBuildOutput: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: 34)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.PreviewPanel")
    }

    private var header: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 405
            HStack(spacing: 4) {
                if !compact {
                    Text(L10n.text("Preview"))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.text)
                }
                previewSelector
                Spacer(minLength: 0)
                let live = canvas.settings.isInteractive
                Button(action: canvas.toggleInteraction) {
                    HStack(spacing: 3) {
                        Text(verbatim: live ? "\u{E034}" : "\u{E037}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 15))
                        if proxy.size.width >= 300 {
                            Text(L10n.tr(live ? "Interactive" : "Static"))
                                .font(.system(size: 11))
                        }
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 26)
                    .foregroundColor(live ? theme.editorColors.controlPositive : theme.editorColors.text)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(live ? theme.editorColors.controlPositive.opacity(0.13) : .clear))
                }
                .buttonStyle(EditorFieldButtonStyle(theme: theme))
                .accessibilityLabel(L10n.tr(live ? "Static" : "Interactive"))
                .accessibilityIdentifier("AdaEditor.PreviewViewport.Interactive")
                .editorCommandHelp(live ? "Static" : "Interactive")
                .disabled(retainedPreviewView == nil)
                EditorCanvasButton(symbol: "\u{E042}", title: "Reset preview", action: canvas.reset)
                    .disabled(!live)
                EditorCanvasButton(symbol: "\u{E5D5}", title: "Rebuild Preview", shortcut: EditorWorkspaceShortcut.rebuildPreview.label, action: onRebuild)
                if canvas.placement == .detached {
                    EditorCanvasButton(symbol: "\u{E5C4}", title: "Dock preview", action: canvas.dock)
                } else {
                    EditorCanvasButton(
                        symbol: canvas.placement == .expanded ? "\u{E5D1}" : "\u{E5D0}",
                        title: "Expand preview",
                        selected: canvas.placement == .expanded,
                        action: canvas.expand
                    )
                    #if !os(iOS)
                    EditorCanvasButton(symbol: "\u{E89E}", title: "Detach preview") {
                        canvas.detach(owner: workbench) { self }
                    }
                    #endif
                    EditorCanvasButton(symbol: "\u{E5CD}", title: "Close Preview", action: onHide)
                        .accessibilityIdentifier("AdaEditor.PreviewPanel.Close")
                }
            }
            .padding(.horizontal, 6)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(theme.editorColors.surface)
        }
    }

    @ViewBuilder
    private var previewSelector: some View {
        let declarations = declarations
        if declarations.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(declarations, id: \.id) { declaration in
                        Button(action: { onSelectPreview(declaration) }) {
                            Text(L10n.tr(declaration.title))
                                .font(.system(size: 10))
                                .foregroundColor(declaration.id == selectedPreviewID ? theme.editorColors.text : theme.editorColors.muted)
                                .padding(.horizontal, 7)
                                .frame(height: 22)
                                .background(RoundedRectangleShape(cornerRadius: 5).fill(selectorBackground(for: declaration)))
                        }
                        .buttonStyle(DefaultButtonStyle())
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch status {
        case .hidden:
            EmptyView()
        case .unavailable(let message):
            messageView(title: "Preview unavailable", message: message)
        case .available(let declarations):
            let selected = declarations.first { $0.id == selectedPreviewID } ?? declarations.first
            messageView(title: selected?.title ?? "Preview", message: "Build the preview to render it.")
        case let .building(declaration, message):
            if let retainedPreviewView {
                retainedPreviewContent(retainedPreviewView) {
                    statusBanner(title: declaration.title, message: message, showsBuildOutputButton: false, isBuilding: true)
                }
            } else {
                progressView(title: declaration.title, message: message)
            }
        case .loaded(_, let view):
            EditorDeviceCanvas(canvas: canvas, view: view)
        case let .failed(declaration, message, hasBuildOutput):
            if let retainedPreviewView {
                retainedPreviewContent(retainedPreviewView) {
                    statusBanner(
                        title: declaration?.title ?? "Preview failed",
                        message: message,
                        showsBuildOutputButton: hasBuildOutput
                    )
                }
            } else {
                messageView(title: declaration?.title ?? "Preview failed", message: message, showsBuildOutputButton: hasBuildOutput)
            }
        }
    }

    private var declarations: [EditorPreviewDeclaration] {
        switch status {
        case .available(let declarations):
            return declarations
        case .building(let declaration, _),
            .loaded(let declaration, _):
            return [declaration]
        case .failed(let declaration, _, _):
            return declaration.map { [$0] } ?? []
        case .hidden,
            .unavailable:
            return []
        }
    }

    private func selectorBackground(for declaration: EditorPreviewDeclaration) -> Color {
        declaration.id == selectedPreviewID ? theme.editorColors.blue.opacity(0.22) : theme.editorColors.surfaceElevated
    }

    private func progressView(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                EditorFlipLoadingIndicator(color: theme.editorColors.blue)
                    .accessibilityIdentifier("AdaEditor.Preview.BuildFlip")
                Text(L10n.tr(title))
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.text)
            }
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            RoundedRectangleShape(cornerRadius: 2)
                .fill(theme.editorColors.blue.opacity(0.32))
                .frame(width: 180, height: 4)
                .overlay(anchor: .leading) {
                    RoundedRectangleShape(cornerRadius: 2)
                        .fill(theme.editorColors.blue)
                        .frame(width: 72, height: 4)
                }
            showBuildOutputButton
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func retainedPreviewContent<Overlay: View>(
        _ view: UIView,
        @ViewBuilder overlay: @escaping () -> Overlay
    ) -> some View {
        ZStack(anchor: .topLeading) {
            EditorDeviceCanvas(canvas: canvas, view: view)
            overlay()
                .padding(12)
        }
    }

    private func statusBanner(
        title: String,
        message: String,
        showsBuildOutputButton: Bool,
        isBuilding: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if isBuilding {
                    EditorFlipLoadingIndicator(size: 12, color: theme.editorColors.blue)
                        .accessibilityIdentifier("AdaEditor.Preview.BannerFlip")
                }
                Text(L10n.tr(title))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(theme.editorColors.text)
            }
            Text(message)
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.muted)
            if showsBuildOutputButton {
                showBuildOutputButton
            }
        }
        .padding(10)
        .background(RoundedRectangleShape(cornerRadius: 7).fill(theme.editorColors.surfaceElevated.opacity(0.94)))
        .overlay {
            RoundedRectangleShape(cornerRadius: 7)
                .stroke(theme.editorColors.border, lineWidth: 1)
        }
    }

    private func messageView(title: String, message: String, showsBuildOutputButton: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr(title))
                .font(.system(size: 13))
                .foregroundColor(theme.editorColors.text)
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
            if showsBuildOutputButton {
                showBuildOutputButton
                    .padding(.top, 2)
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var showBuildOutputButton: some View {
        Button(action: onShowBuildOutput) {
            Text(L10n.text("Show Build Output"))
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.blue)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.blue.opacity(0.12)))
        }
        .buttonStyle(DefaultButtonStyle())
    }
}

struct EditorPreviewSplitLayout {
    static let defaultPreviewWidth: Float = 360
    static let minimumPreviewWidth: Float = 260
    static let minimumEditorWidth: Float = 320
    static let dividerWidth = AdaEngineStyleLayoutSpec.workspaceDividerSize

    static func previewWidth(requestedWidth: Float, availableWidth: Float) -> Float {
        let maximumWidth = max(0, availableWidth - dividerWidth - minimumEditorWidth)
        guard maximumWidth >= minimumPreviewWidth else {
            return maximumWidth
        }
        return min(max(requestedWidth, minimumPreviewWidth), maximumWidth)
    }
}

/// Observes only the saved state of its document, so a save rebuilds the tab title and not the workbench.
private struct EditorWorkbenchTabTitle: View {
    let title: String
    let saveState: EditorDocumentSaveState

    var body: some View {
        Text(saveState.isDirty ? "\(title) *" : title)
    }
}
