@_spi(AdaEngine) import AdaEngine

/// Everything a hierarchy row draws, so LazyVStack can keep rows whose key did not change.
struct EditorSceneHierarchyRowKey: Equatable {
    struct Chrome: Equatable {
        var compact: Bool
        var touchSelection: Bool
        var canAddGroup: Bool
        var acceptsSceneDrop: Bool
        var canOpenPrefab: Bool
        var canChangeColor: Bool
    }

    var documentID: String
    var item: EditorSceneHierarchyItem
    var isRoot: Bool
    var isRenaming: Bool
    var isDropTarget: Bool
    var isFiltering: Bool
    var height: Float
    var stacksMatchLabel: Bool
    var chrome: Chrome
}

/// The sidebar callbacks a row action may run. It does not hold the sidebar, whose state owns the row inputs.
struct EditorSceneHierarchyRowActions {
    var onSelectEntity: (String) -> Void
    var onToggleEntityExpanded: (String) -> Void
    var onAddEntity: (String?) -> Void
    var onAddGroup: ((String?) -> Void)?
    var onSetEntityEnabled: (String, Bool) -> Void
    var onOpenPrefab: (@MainActor (String) async throws -> Void)?
    var onSetEntityColor: ((String, EditorSceneHierarchyColor?) -> Void)?
    var onRenameEntity: (String, String) -> Void
    var onDeleteEntity: (String) -> Void
    var onDuplicateEntity: (String) -> Void
    var onCopyEntity: (String) -> Void
    var onPasteEntity: (String?) -> Void
    var onReparentEntity: (String, String) -> Void
    var sceneDrop: EditorAgentSceneDrop?
    var resolveDraggedEntity: (String) -> EditorAgentSceneContext?
}

/// The latest sidebar inputs for actions of rows that were built during an earlier update.
@MainActor
final class EditorSceneHierarchyRowInputs {
    private(set) var actions: EditorSceneHierarchyRowActions?
    private(set) var items: [EditorSceneHierarchyItem] = []
    private(set) var sceneModel: EditorSceneModel?
    private(set) var geometry: GeometryProxy?
    private(set) var scroll: ScrollViewProxy?
    private var filter: Filter?

    private struct Filter: Equatable {
        let query: String
        let componentType: String?
        let language: EditorLanguage
    }

    func visibleItems(for model: EditorSceneModel, query: String, componentType: String?) -> [EditorSceneHierarchyItem] {
        let current = Filter(query: query, componentType: componentType, language: EditorLocalization.shared.language)
        if filter == current, let sceneModel, sceneModel.entities == model.entities,
           sceneModel.editor?.expandedEntities == model.editor?.expandedEntities,
           sceneModel.editor?.selectedEntity == model.editor?.selectedEntity {
            return items
        }
        filter = current
        return EditorSceneHierarchyModel.visibleItems(
            for: model, query: query, componentType: componentType, includesResources: false, localize: L10n.tr
        )
    }

    func update(
        actions: EditorSceneHierarchyRowActions,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel
    ) {
        self.actions = actions
        self.items = items
        self.sceneModel = sceneModel
    }

    func update(geometry: GeometryProxy) {
        self.geometry = geometry
    }

    func update(scroll: ScrollViewProxy) {
        self.scroll = scroll
    }

    /// Releases the document and callbacks once the hierarchy leaves the screen.
    func reset() {
        actions = nil
        filter = nil
        items = []
        sceneModel = nil
        geometry = nil
        scroll = nil
    }
}

/// Scene tabs for hierarchy hosts that do not mount the desktop workbench chrome.
struct EditorHierarchySceneTabs: View {
    @Environment(\.theme) private var theme
    let workbench: EditorWorkbenchViewModel
    let activeID: String?
    let onSelect: (String) -> Void

    var body: some View {
        let scenes = workbench.openDocuments.compactMap { document -> EditorSceneDocument? in
            if case let .scene(scene) = document {
                return scene
            }
            return nil
        }
        if scenes.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(scenes, id: \.id) { scene in
                        Button { onSelect(scene.id) } label: {
                            Text(scene.title)
                                .font(.system(size: 12))
                                .foregroundColor(theme.editorColors.text)
                                .padding(.horizontal, 12)
                                .frame(minWidth: 44, minHeight: 44)
                                .background(
                                    RoundedRectangleShape(cornerRadius: 4)
                                        .fill(scene.id == activeID ? theme.editorColors.blue.opacity(0.25) : theme.editorColors.surfaceElevated)
                                )
                        }
                        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                        .accessibilityIdentifier("AdaEditor.SceneHierarchy.Tab.\(scene.id)")
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 44)
        }
    }
}
