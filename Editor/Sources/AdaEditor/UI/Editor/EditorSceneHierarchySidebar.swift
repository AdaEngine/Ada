@_spi(AdaEngine) import AdaEngine
import Foundation

enum EditorSceneHierarchyPresentation {
    case workspacePanel
    case embedded
}

struct EditorSceneHierarchySidebar: View {
    let document: EditorSceneDocument?
    let presentation: EditorSceneHierarchyPresentation
    let showsHeader: Bool
    let showsGroupShortcut: Bool
    let touchSelection: Bool
    let onSelectEntity: (String) -> Void
    let onToggleEntityExpanded: (String) -> Void
    let onAddEntity: (String?) -> Void
    let onAddGroup: ((String?) -> Void)?
    let onSetEntityEnabled: (String, Bool) -> Void
    let onRenameEntity: (String, String) -> Void
    let onDeleteEntity: (String) -> Void
    let onDuplicateEntity: (String) -> Void
    let onCopyEntity: (String) -> Void
    let onPasteEntity: (String?) -> Void
    let onReparentEntity: (String, String) -> Void
    let sceneDrop: EditorAgentSceneDrop?
    let resolveDraggedEntity: (String) -> EditorAgentSceneContext?

    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    @State private var renamingEntityID: String?
    @State private var renameDraft = ""
    @State private var draggedEntityID: String?
    @State private var dropTargetEntityID: String?
    @State private var searchText = ""

    private var compactChrome: Bool {
        AdaEngineStyleLayoutSpec.usesCompactWorkspace && presentation == .embedded && !usesTouchSelection
    }

    private var rowHeight: Float { compactChrome ? 24 : 34 }

    init(
        document: EditorSceneDocument?,
        presentation: EditorSceneHierarchyPresentation = .workspacePanel,
        showsHeader: Bool = true,
        showsGroupShortcut: Bool = true,
        touchSelection: Bool = false,
        onSelectEntity: @escaping (String) -> Void,
        onToggleEntityExpanded: @escaping (String) -> Void,
        onAddEntity: @escaping (String?) -> Void = { _ in },
        onAddGroup: ((String?) -> Void)? = nil,
        onSetEntityEnabled: @escaping (String, Bool) -> Void = { _, _ in },
        onRenameEntity: @escaping (String, String) -> Void = { _, _ in },
        onDeleteEntity: @escaping (String) -> Void = { _ in },
        onDuplicateEntity: @escaping (String) -> Void = { _ in },
        onCopyEntity: @escaping (String) -> Void = { _ in },
        onPasteEntity: @escaping (String?) -> Void = { _ in },
        onReparentEntity: @escaping (String, String) -> Void = { _, _ in },
        sceneDrop: EditorAgentSceneDrop? = nil,
        resolveDraggedEntity: @escaping (String) -> EditorAgentSceneContext? = { _ in nil }
    ) {
        self.document = document
        self.presentation = presentation
        self.showsHeader = showsHeader
        self.showsGroupShortcut = showsGroupShortcut
        self.touchSelection = touchSelection
        self.onSelectEntity = onSelectEntity
        self.onToggleEntityExpanded = onToggleEntityExpanded
        self.onAddEntity = onAddEntity
        self.onAddGroup = onAddGroup
        self.onSetEntityEnabled = onSetEntityEnabled
        self.onRenameEntity = onRenameEntity
        self.onDeleteEntity = onDeleteEntity
        self.onDuplicateEntity = onDuplicateEntity
        self.onCopyEntity = onCopyEntity
        self.onPasteEntity = onPasteEntity
        self.onReparentEntity = onReparentEntity
        self.sceneDrop = sceneDrop
        self.resolveDraggedEntity = resolveDraggedEntity
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsHeader { hierarchyHeader }
            searchField

            if let document, let sceneModel = document.sceneModel {
                let items = EditorSceneHierarchyModel.visibleItems(for: sceneModel, query: searchText, includesResources: false)
                GeometryReader { geometry in
                    ZStack(anchor: .topLeading) {
                        hierarchyBackground(sceneModel: sceneModel, size: geometry.size)

                        ScrollViewReader { scroll in
                            ScrollView(showsIndicators: true) {
                                LazyVStack(items, id: \.id, alignment: .leading, spacing: 0, estimatedRowHeight: rowHeight, rowHeight: { _ in rowHeight }) { item in
                                    hierarchyRow(item, items: items, sceneModel: sceneModel, geometry: geometry, scroll: scroll)
                                }
                                .retainingOffscreenRows(upTo: 128)
                                .padding(.horizontal, compactChrome ? 0 : 8)
                                .padding(.bottom, 8)
                                if items.isEmpty && !searchText.isEmpty {
                                    Text(L10n.text("No matching entities"))
                                        .font(.system(size: 11))
                                        .foregroundColor(theme.editorColors.muted)
                                        .padding(12)
                                        .accessibilityIdentifier("AdaEditor.SceneHierarchy.NoResults")
                                }
                            }
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                        }
                    }
                }
            } else {
                emptyState
            }
        }
        .background(panelBackground)
        .mask(panelMask)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("AdaEditor.SceneHierarchy")
        .onChange(of: document?.id) { previous, _ in invalidateDrag(documentID: previous) }
        .onDisappear { invalidateDrag(documentID: document?.id) }
    }

    @ViewBuilder
    private var hierarchyHeader: some View {
        switch presentation {
        case .workspacePanel:
            adaEditorPanelTitle("HIERARCHY", trailing: trailingTitle, theme: theme)
        case .embedded:
            HStack(spacing: compactChrome ? 3 : 8) {
                Text(L10n.text("Hierarchy"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(compactChrome ? 2 : 1)
                    .padding(.horizontal, compactChrome ? 0 : 8)
                    .frame(height: compactChrome ? 26 : 30)
                    .background(RoundedRectangleShape(cornerRadius: 6).fill(compactChrome ? .clear : theme.editorColors.blue.opacity(0.16)))
                Spacer(minLength: 0)
                if !compactChrome {
                    Text(trailingTitle)
                        .font(.system(size: 10))
                        .foregroundColor(theme.editorColors.muted)
                        .lineLimit(1)
                }
                if showsGroupShortcut, let onAddGroup {
                    Button(action: { onAddGroup(nil) }) {
                        Text("\u{E2CC}")
                            .font(AdaEditorMaterialSymbolFont.font(size: compactChrome ? AdaEngineStyleLayoutSpec.workspaceIconSize : 16))
                            .foregroundColor(theme.editorColors.blue)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.AddGroup")
                }
                Button(action: { onAddEntity(defaultParentID) }) {
                    HStack(spacing: 0) {
                        #if os(iOS)
                            Text("\u{E145}")
                                .font(AdaEditorMaterialSymbolFont.font(size: 18))
                        #else
                            Text("\u{E145}")
                                .font(AdaEditorMaterialSymbolFont.font(size: compactChrome ? AdaEngineStyleLayoutSpec.workspaceIconSize : 16))
                        #endif
                    }
                    .foregroundColor(theme.editorColors.blue)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangleShape(cornerRadius: 6).fill(compactChrome ? .clear : theme.editorColors.blue.opacity(0.14)))
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                .accessibilityIdentifier("AdaEditor.SceneHierarchy.AddEntity")
            }
            .frame(height: compactChrome ? AdaEngineStyleLayoutSpec.workspaceHeaderHeight : 32)
            .padding(.horizontal, compactChrome ? 8 : 10)
            .padding(.vertical, compactChrome ? 0 : 10)
            .background(compactChrome ? theme.editorColors.surface : .clear)
            RectangleShape()
                .fill(compactChrome ? theme.editorColors.border : theme.editorColors.border.opacity(0.45))
                .frame(height: 1)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Text("\u{E8B6}")
                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                .foregroundColor(theme.editorColors.muted)
            TextField(L10n.text("Search entities…"), text: $searchText)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.text)
                .frame(minWidth: 0, maxWidth: .infinity)
                .accessibilityIdentifier("AdaEditor.SceneHierarchy.Search")
            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Text("\u{E5CD}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.muted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.SceneHierarchy.ClearSearch")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: compactChrome ? 26 : 30)
        .background(RoundedRectangleShape(cornerRadius: compactChrome ? 3 : 5).fill(theme.editorColors.background))
        .overlay {
            if compactChrome {
                adaEditorPanelBorder(theme: theme, cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
            }
        }
        .padding(compactChrome ? 6 : 8)
    }

    private var panelBackground: some View {
        RoundedRectangleShape(cornerRadius: presentation == .embedded ? 0 : metrics.panelsRoundedCorner)
            .fill(presentation == .embedded && !compactChrome ? theme.editorColors.surface : theme.editorColors.surfaceElevated)
    }

    private var panelMask: RoundedRectangleShape {
        RoundedRectangleShape(cornerRadius: presentation == .embedded ? 0 : metrics.panelsRoundedCorner)
    }

    private var trailingTitle: String {
        guard let document, let sceneModel = document.sceneModel else {
            return ""
        }

        return "\(sceneModel.entities.count) entities"
    }

    private var usesTouchSelection: Bool {
        #if os(visionOS)
            true
        #else
            touchSelection
        #endif
    }

    private var defaultParentID: String? {
        document?.sceneModel?.editor?.selectedEntity ?? document?.sceneModel?.rootEntityID
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text("\u{E24B}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                    .foregroundColor(theme.editorColors.muted)
                Text(L10n.text("No scene open"))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.text)
                    .lineLimit(1)
            }
            Text(L10n.text("Open a scene file to inspect its entities."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.EmptyState")
    }

    private func hierarchyBackground(sceneModel: EditorSceneModel, size: Size) -> some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .contextMenu {
                if let onAddGroup {
                    Button(L10n.text("Add Group")) { onAddGroup(nil) }
                }
                Button(L10n.text("Add")) {
                    onAddEntity(sceneModel.rootEntityID)
                }
                Button(L10n.text("Paste")) {
                    onPasteEntity(sceneModel.rootEntityID)
                }
            }
            .accessibilityIdentifier("AdaEditor.SceneHierarchy.Background")
    }

    private func hierarchyRow(
        _ item: EditorSceneHierarchyItem,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel,
        geometry: GeometryProxy,
        scroll: ScrollViewProxy
    ) -> some View {
        EditorHoverRow { isHovered in
            hierarchyRowContent(item, items: items, sceneModel: sceneModel, geometry: geometry, scroll: scroll, isHovered: isHovered)
        }
    }

    private func hierarchyRowContent(
        _ item: EditorSceneHierarchyItem,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel,
        geometry: GeometryProxy,
        scroll: ScrollViewProxy,
        isHovered: Bool
    ) -> some View {
        let isDropTarget = dropTargetEntityID == item.id
        return HStack(alignment: .center, spacing: 4) {
            Button(action: {
                if item.hasChildren {
                    onToggleEntityExpanded(item.id)
                }
            }) {
                Text(disclosureIcon(for: item))
                    .font(AdaEditorMaterialSymbolFont.font(size: 13))
                    .foregroundColor(item.hasChildren ? theme.editorColors.muted : Color.clear)
                    .frame(width: 16, height: rowHeight)
            }
            .buttonStyle(DefaultButtonStyle())

            if renamingEntityID == item.id {
                HStack(spacing: 8) {
                    Text(EditorSceneHierarchyIcon.symbol(for: item))
                        .font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.blue)
                        .frame(width: 18, height: 18)
                        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Icon.\(item.id)")
                    TextField(L10n.text("Entity name"), text: Binding(get: { renameDraft }, set: { renameDraft = $0 }))
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(theme.editorColors.text)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 60, maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                        .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surface))
                        .accessibilityIdentifier("AdaEditor.SceneHierarchy.RenameField.\(item.id)")
                    renameButton(symbol: "\u{E86C}", identifier: "Confirm", action: commitRename)
                    renameButton(symbol: "\u{E5CD}", identifier: "Cancel", action: cancelRename)
                }
                .frame(height: rowHeight)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 0) {
                    if usesTouchSelection {
                        Button(action: { onSelectEntity(item.id) }) {
                            HStack(spacing: 8) {
                                Text(EditorSceneHierarchyIcon.symbol(for: item))
                                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                                    .foregroundColor(item.isSelected ? theme.editorColors.blue : theme.editorColors.muted)
                                    .frame(width: 18, height: 18)
                                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.Icon.\(item.id)")
                                Text(item.name)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(item.isEnabled ? theme.editorColors.text : theme.editorColors.muted)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .layoutPriority(1)
                            }
                            .frame(height: rowHeight)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .mask(RectangleShape())
                        }.buttonStyle(DefaultButtonStyle())
                            .onPrimaryInteraction { onSelectEntity(item.id) }
                            .accessibilityIdentifier("AdaEditor.SceneHierarchy.Select.\(item.id)")
                    } else {
                        HStack(spacing: 8) {
                            Text(EditorSceneHierarchyIcon.symbol(for: item))
                                .font(AdaEditorMaterialSymbolFont.font(size: compactChrome ? AdaEngineStyleLayoutSpec.workspaceIconSize : 16))
                                .foregroundColor(item.isSelected ? theme.editorColors.blue : theme.editorColors.muted)
                                .frame(width: 18, height: 18)
                                .accessibilityIdentifier("AdaEditor.SceneHierarchy.Icon.\(item.id)")
                            Text(item.name)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(item.isEnabled ? theme.editorColors.text : theme.editorColors.muted)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                        }
                        .frame(height: rowHeight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mask(RectangleShape())
                        .gesture(
                            TapGesture()
                                .onEnded {
                                    if sceneDrop == nil || draggedEntityID != item.id {
                                        onSelectEntity(item.id)
                                    }
                                }
                                .simultaneously(with: hierarchyDragGesture(
                                    for: item, items: items, sceneModel: sceneModel, geometry: geometry, scroll: scroll
                                ))
                        )
                        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Select.\(item.id)")
                    }

                    Button(action: { onSetEntityEnabled(item.id, !item.isEnabled) }) {
                        Text(item.isEnabled ? "\u{E8F4}" : "\u{E8F5}")
                            .font(AdaEditorMaterialSymbolFont.font(size: compactChrome ? AdaEngineStyleLayoutSpec.workspaceIconSize : 15))
                            .foregroundColor(item.isEnabled ? theme.editorColors.muted : theme.editorColors.blue)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(DefaultButtonStyle())
                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.Visibility.\(item.id)")
                }
                .frame(height: rowHeight)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4 + Float(item.level) * (compactChrome ? 13 : 16))
        .padding(.trailing, compactChrome ? 4 : 0)
        .background(rowBackground(item: item, isHovered: isHovered, isDropTarget: isDropTarget))
        .overlay(anchor: .leading) {
            if item.isSelected {
                RectangleShape()
                    .fill(theme.editorColors.blue)
                    .frame(width: compactChrome ? 2 : 3, height: compactChrome ? rowHeight : 26)
                    .allowsHitTesting(false)
            }
        }
        .overlay(anchor: .bottom) {
            if !compactChrome {
                theme.editorColors.border.opacity(0.72)
                    .frame(height: 1)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("AdaEditor.SceneHierarchy.Separator.\(item.id)")
            }
        }
        .contextMenu(onPresent: { onSelectEntity(item.id) }) {
            if let onAddGroup {
                Button(L10n.text("Add Child Group")) { onAddGroup(item.id) }
            }
            Button(L10n.text("Add Child")) {
                onAddEntity(item.id)
            }
            Divider()
            Button(item.isEnabled ? L10n.text("Hide") : L10n.text("Show")) {
                onSetEntityEnabled(item.id, !item.isEnabled)
            }
            Button(L10n.text("Rename")) {
                beginRename(item)
            }
            if !sceneModel.isRootEntity(item.id) {
                Button(L10n.text("Duplicate")) {
                    onDuplicateEntity(item.id)
                }
            }
            Button(L10n.text("Copy")) {
                onCopyEntity(item.id)
            }
            Button(L10n.text("Paste as Child")) {
                onPasteEntity(item.id)
            }
            if !sceneModel.isRootEntity(item.id) {
                Divider()
                Button(L10n.text("Delete"), role: .destructive) {
                    onDeleteEntity(item.id)
                }
            }
        }
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Row.\(item.id)")
    }

    private func disclosureIcon(for item: EditorSceneHierarchyItem) -> String {
        guard item.hasChildren else {
            return ""
        }

        return item.isExpanded ? "\u{E5CF}" : "\u{E5CC}"
    }

    private func rowBackground(item: EditorSceneHierarchyItem, isHovered: Bool, isDropTarget: Bool) -> some View {
        let color =
            if isDropTarget {
                theme.editorColors.blue.opacity(0.38)
            } else if item.isSelected {
                theme.editorColors.blue.opacity(0.24)
            } else if isHovered {
                theme.editorColors.surface
            } else {
                Color.clear
            }
        let state = isDropTarget ? "dropTarget" : (item.isSelected ? "selected" : (isHovered ? "hovered" : "normal"))
        return RoundedRectangleShape(cornerRadius: compactChrome ? 0 : 5)
            .fill(color)
            .allowsHitTesting(false)
            .accessibilityIdentifier("AdaEditor.SceneHierarchy.RowState.\(item.id).\(state)")
    }

    private func beginRename(_ item: EditorSceneHierarchyItem) {
        onSelectEntity(item.id)
        renamingEntityID = item.id
        renameDraft = item.name
    }

    private func commitRename() {
        guard let renamingEntityID else {
            return
        }
        let name = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return
        }
        onRenameEntity(renamingEntityID, name)
        cancelRename()
    }

    private func cancelRename() {
        renamingEntityID = nil
        renameDraft = ""
    }

    private func renameButton(symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: 14))
                .foregroundColor(theme.editorColors.text)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Rename.\(identifier)")
    }

    private func hierarchyDragGesture(
        for item: EditorSceneHierarchyItem,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel,
        geometry: GeometryProxy,
        scroll: ScrollViewProxy
    ) -> some Gesture {
        let source = document.map { EditorAgentSceneDrop.Source(documentID: $0.id, entityID: item.id) }
        let isRoot = sceneModel.isRootEntity(item.id)
        return DragGesture(minimumDistance: 8)
            .requiringMouseRelease(sceneDrop != nil)
            .onChanged { value in
                guard !isRoot || sceneDrop != nil else {
                    return
                }
                if let source, draggedEntityID != item.id {
                    sceneDrop?.begin(source: source)
                }
                draggedEntityID = item.id
                if let source {
                    sceneDrop?.update(source: source, at: value.location)
                }
                dropTargetEntityID = isRoot ? nil : dragTargetEntityID(
                    for: item, value: value, items: items, sceneModel: sceneModel, geometry: geometry, scroll: scroll
                )
            }
            .onEnded { value in
                defer {
                    draggedEntityID = nil
                    dropTargetEntityID = nil
                }
                guard draggedEntityID == item.id else {
                    return
                }
                if let source, let sceneDrop, sceneDrop.finish(source: source, at: value.location, resolve: { resolveDraggedEntity(item.id) }) {
                    return
                }
                guard
                    !isRoot,
                    let targetID = dragTargetEntityID(
                        for: item, value: value, items: items, sceneModel: sceneModel, geometry: geometry, scroll: scroll
                    )
                else {
                    return
                }
                onReparentEntity(item.id, targetID)
            }
            .onCancelled {
                draggedEntityID = nil
                dropTargetEntityID = nil
                if let source {
                    sceneDrop?.cancel(source: source)
                }
            }
    }

    private func invalidateDrag(documentID: String?) {
        draggedEntityID = nil
        dropTargetEntityID = nil
        if let documentID {
            sceneDrop?.invalidateSource(documentID: documentID)
        }
    }

    private func dragTargetEntityID(
        for item: EditorSceneHierarchyItem,
        value: DragGesture.Value,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel,
        geometry: GeometryProxy,
        scroll: ScrollViewProxy
    ) -> String? {
        guard let sourceIndex = items.firstIndex(where: { $0.id == item.id }) else {
            return nil
        }
        let targetIndex: Int
        if sceneDrop != nil {
            let viewport = geometry.frame(in: .global)
            guard viewport.contains(point: value.location) else {
                return nil
            }
            let contentY = value.location.y - viewport.minY + scroll.scrollOffset().y
            targetIndex = Int((contentY / rowHeight).rounded(.down))
        } else {
            let rowOffset = Int((value.translation.height / rowHeight).rounded())
            targetIndex = min(items.count - 1, max(0, sourceIndex + rowOffset))
        }
        guard items.indices.contains(targetIndex), targetIndex != sourceIndex else {
            return nil
        }
        let target = items[targetIndex]
        return sceneModel.canReparentEntity(item.id, to: target.id) ? target.id : nil
    }
}

enum EditorSceneHierarchyIcon {
    static let entity = "\u{E97A}"
    static let image = "\u{E3F4}"
    static let audio = "\u{EB82}"
    static let scene = "\u{E2C7}"
    static let csgGroup = "\u{E53B}"
    static let csgCube = "\u{F720}"
    static let csgSphere = "\u{E9C9}"
    static let csgCylinder = "\u{F20E}"

    static let allSymbols = [entity, image, audio, scene, csgGroup, csgCube, csgSphere, csgCylinder]

    static func symbol(for item: EditorSceneHierarchyItem) -> String {
        switch item.csgKind {
        case .some(.group): return csgGroup
        case .some(.operand(.box)): return csgCube
        case .some(.operand(.sphere)): return csgSphere
        case .some(.operand(.cylinder)): return csgCylinder
        case nil: break
        }
        let componentNames = item.componentNames.map { $0.lowercased() }
        if componentNames.contains(where: { $0.contains("sceneinstance") }) {
            return scene
        }
        if componentNames.contains(where: { $0.contains("sprite") || $0.contains("texture") }) {
            return image
        }
        if componentNames.contains(where: { $0.contains("audio") }) {
            return audio
        }
        return entity
    }
}
