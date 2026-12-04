@_spi(AdaEngine) import AdaEngine

/// Everything a hierarchy row draws, so LazyVStack can keep rows whose key did not change.
struct EditorSceneHierarchyRowKey: Equatable {
    struct Chrome: Equatable {
        var compact: Bool
        var touchSelection: Bool
        var canAddGroup: Bool
        var acceptsSceneDrop: Bool
    }

    var documentID: String
    var item: EditorSceneHierarchyItem
    var isRoot: Bool
    var isRenaming: Bool
    var isDropTarget: Bool
    var chrome: Chrome
}

/// The sidebar callbacks a row action may run. It does not hold the sidebar, whose state owns the row inputs.
struct EditorSceneHierarchyRowActions {
    var onSelectEntity: (String) -> Void
    var onToggleEntityExpanded: (String) -> Void
    var onAddEntity: (String?) -> Void
    var onAddGroup: ((String?) -> Void)?
    var onSetEntityEnabled: (String, Bool) -> Void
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

    func update(
        actions: EditorSceneHierarchyRowActions,
        items: [EditorSceneHierarchyItem],
        sceneModel: EditorSceneModel,
        geometry: GeometryProxy
    ) {
        self.actions = actions
        self.items = items
        self.sceneModel = sceneModel
        self.geometry = geometry
    }

    func update(scroll: ScrollViewProxy) {
        self.scroll = scroll
    }

    /// Releases the document and callbacks once the hierarchy leaves the screen.
    func reset() {
        actions = nil
        items = []
        sceneModel = nil
        geometry = nil
        scroll = nil
    }
}
