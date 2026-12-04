@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite("Scene hierarchy selection updates", .serialized)
struct EditorSceneHierarchySelectionTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneHierarchySelectionTests")))
        }
    }

    @Test("Changing the selected entity rebuilds only the rows whose appearance changed")
    func selectionRebuildsOnlyChangedRows() throws {
        var model = EditorSceneModel.default(projectName: "Selection scene")
        for index in 0..<120 { _ = model.addEntity(name: "Entity \(index)", parentID: nil) }
        let ids = model.entities.map(\.id)
        let first = ids[2]
        let second = ids[5]
        model.selectEntity(first)
        let container = UIContainerView(rootView: Host(sidebar: sidebar(model)))
        container.frame = Rect(x: 0, y: 0, width: 320, height: 900)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        #expect(rowState(container, first) == "selected")

        let wasEnabled = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = wasEnabled }
        UILayoutDebugCounters.reset()
        model.selectEntity(second)
        container.updateRootView(Host(sidebar: sidebar(model)))
        container.update(1.0 / 60.0)
        container.layoutIfNeeded()
        let rebuilds = UILayoutDebugCounters.snapshot.rebuilds

        #expect(rowState(container, first) == "normal")
        #expect(rowState(container, second) == "selected")
        // Roughly 25 rows are visible. Rebuilding all of them costs hundreds of node rebuilds.
        #expect(rebuilds < 60, "Selection rebuilt \(rebuilds) nodes")
    }

    @Test("Reused rows act on the current hierarchy order")
    func reusedRowsUseCurrentItems() throws {
        var model = EditorSceneModel.default(projectName: "Reorder scene")
        let parent = model.addEntity(name: "Parent", parentID: nil)
        let child = model.addEntity(name: "Child", parentID: parent.id)
        let sibling = model.addEntity(name: "Sibling", parentID: nil)
        if model.editor?.expandedEntities.contains(parent.id) == true {
            model.toggleEntityExpanded(parent.id)
        }
        var reparented: (String, String)?
        let make = { (model: EditorSceneModel) in
            EditorSceneHierarchySidebar(
                document: Self.document(model),
                presentation: .embedded,
                onSelectEntity: { _ in },
                onToggleEntityExpanded: { _ in },
                onReparentEntity: { reparented = ($0, $1) }
            )
        }
        let container = UIContainerView(rootView: Host(sidebar: make(model)))
        container.frame = Rect(x: 0, y: 0, width: 320, height: 600)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        // Expanding the parent inserts its child above the sibling without changing the sibling row.
        model.toggleEntityExpanded(parent.id)
        container.updateRootView(Host(sidebar: make(model)))
        container.update(1.0 / 60.0)
        container.layoutIfNeeded()
        let root = container.viewTree.rootNode
        let siblingRow = try #require(root.uiCollectNodes { $0.accessibilityIdentifier == "AdaEditor.SceneHierarchy.Select.\(sibling.id)" }.first)
        let frame = siblingRow.visualAbsoluteFrame()
        let start = Point(x: frame.midX, y: frame.midY)
        let rowHeight = frame.height
        // Drag the sibling one row up: in the current order that row is the child, not the parent.
        for (phase, offset) in [(MouseEvent.Phase.began, Float(0)), (.changed, -rowHeight * 0.5), (.changed, -rowHeight), (.ended, -rowHeight)] {
            container.onMouseEvent(MouseEvent(
                window: .empty,
                button: .left,
                mousePosition: Point(x: start.x, y: start.y + offset),
                phase: phase,
                modifierKeys: [],
                time: 1
            ))
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
        let names = Dictionary(uniqueKeysWithValues: model.entities.map { ($0.id, $0.name) })
        let order = root.uiCollectNodes { $0.accessibilityIdentifier?.hasPrefix("AdaEditor.SceneHierarchy.Select.") == true }
            .sorted { $0.visualAbsoluteFrame().minY < $1.visualAbsoluteFrame().minY }
            .compactMap { $0.accessibilityIdentifier.map { names[String($0.dropFirst("AdaEditor.SceneHierarchy.Select.".count))] ?? "?" } }
        let result = try #require(reparented, "Rows: \(order)")
        #expect(result.0 == sibling.id)
        #expect(result.1 == child.id, "Target \(names[result.1] ?? "?"); rows \(order)")
    }

    @Test("Removing the hierarchy releases the callbacks and document it held")
    func removedHierarchyReleasesItsInputs() async throws {
        final class Owner {}
        weak var released: Owner?
        var model = EditorSceneModel.default(projectName: "Release scene")
        _ = model.addEntity(name: "Entity", parentID: nil)
        let container: UIContainerView<RemovableHost>
        do {
            let owner = Owner()
            released = owner
            let sidebar = EditorSceneHierarchySidebar(
                document: Self.document(model),
                presentation: .embedded,
                onSelectEntity: { _ in _ = owner },
                onToggleEntityExpanded: { _ in }
            )
            container = UIContainerView(rootView: RemovableHost(sidebar: sidebar))
            container.frame = Rect(x: 0, y: 0, width: 320, height: 400)
            container.bounds.size = container.frame.size
            container.layoutIfNeeded()
        }
        #expect(released != nil)

        container.updateRootView(RemovableHost(sidebar: nil))
        // Disappear and lifecycle actions run in main-actor tasks after the update, like the other UI tests here.
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(1))
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }

        #expect(released == nil)
    }

    private struct RemovableHost: View {
        let sidebar: EditorSceneHierarchySidebar?
        var body: some View {
            if let sidebar {
                sidebar
            } else {
                EmptyView()
            }
        }
    }

    /// Studio hosts the sidebar as a child view, whose state is rebound before its body runs.
    private struct Host: View {
        let sidebar: EditorSceneHierarchySidebar
        var body: some View { sidebar }
    }

    private func sidebar(_ model: EditorSceneModel) -> EditorSceneHierarchySidebar {
        EditorSceneHierarchySidebar(
            document: Self.document(model),
            presentation: .embedded,
            onSelectEntity: { _ in },
            onToggleEntityExpanded: { _ in }
        )
    }

    private static func document(_ model: EditorSceneModel) -> EditorSceneDocument {
        EditorSceneDocument(
            id: "selection-scene",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: nil,
            content: "",
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
    }

    private func rowState<Content: View>(_ container: UIContainerView<Content>, _ id: String) -> String? {
        let prefix = "AdaEditor.SceneHierarchy.RowState.\(id)."
        let node = container.viewTree.rootNode.uiCollectNodes { $0.accessibilityIdentifier?.hasPrefix(prefix) == true }.first
        return node?.accessibilityIdentifier.map { String($0.dropFirst(prefix.count)) }
    }
}
