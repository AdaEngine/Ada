@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Testing

@testable import AdaEditor

/// Counts use the process-wide `UILayoutDebugCounters`, so these tests require serial execution, as in CI.
@MainActor
@Suite("Inspector panel invalidation", .serialized)
struct EditorInspectorPanelInvalidationTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "InspectorPanelInvalidationTests")))
        }
    }

    @Test("Editing the active scene document does not rebuild the scene Inspector panel")
    func sceneDocumentEditsKeepTheInspectorPanel() async throws {
        var model = EditorSceneModel.default(projectName: "Inspector panel")
        let first = model.addEntity(name: "First", parentID: nil)
        let second = model.addEntity(name: "Second", parentID: nil)
        model.selectEntity(first.id)
        let document = try sceneDocument(model)
        let viewModel = EditorViewModel()
        viewModel.workbench.openDocuments = [.scene(document)]
        viewModel.workbench.activeDocumentID = document.id
        viewModel.toolStrip.activeRightTool = "inspector"
        let container = mount(EditorRightSidebarContent(viewModel: viewModel))
        try await settle(container)
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.ContextualInspector") != nil)

        let invalidations = try await countContentInvalidations(in: container) {
            // Selection, the dirty flag and status text change the document but nothing the Inspector panel shows.
            viewModel.workbench.selectSceneEntity(documentID: document.id, entityID: second.id)
        }

        #expect(viewModel.workbench.activeSceneDocument?.sceneModel?.editor?.selectedEntity == second.id)
        #expect(invalidations == 0)
    }

    @Test("The Inspector panel follows switches between scene and other documents")
    func inspectorPanelFollowsTheActiveDocumentKind() async throws {
        let scene = try sceneDocument(EditorSceneModel.default(projectName: "Switch"))
        let text = EditorTextDocument(
            id: "text:Notes.md",
            title: "Notes.md",
            relativePath: "Notes.md",
            language: .markdown,
            content: "notes",
            errorMessage: nil
        )
        let viewModel = EditorViewModel()
        viewModel.workbench.openDocuments = [.scene(scene), .text(text)]
        viewModel.workbench.activeDocumentID = text.id
        viewModel.toolStrip.activeRightTool = "inspector"
        let container = mount(EditorRightSidebarContent(viewModel: viewModel))
        try await settle(container)
        #expect(!viewModel.workbench.activeDocumentIsScene)
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.FileInspector") != nil)

        viewModel.workbench.activeDocumentID = scene.id
        try await settle(container)
        #expect(viewModel.workbench.activeDocumentIsScene)
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.FileInspector") == nil)

        viewModel.workbench.activeDocumentID = text.id
        try await settle(container)
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.FileInspector") != nil)
    }

    @Test("A workbench created with an active scene reports it")
    func initialActiveSceneIsReported() throws {
        let scene = try sceneDocument(EditorSceneModel.default(projectName: "Initial"))
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(scene)], activeDocumentID: scene.id)
        #expect(workbench.activeDocumentIsScene)
        let empty = EditorWorkbenchViewModel(openDocuments: [], activeDocumentID: scene.id)
        #expect(!empty.activeDocumentIsScene)
    }

    @Test("Reattaching the same scene viewport does not rebuild the Inspector")
    func reattachingTheSameViewportKeepsTheInspector() async throws {
        let (viewport, inspector) = try selectedSpriteInspector()
        defer { viewport.disconnect() }
        attach(viewport, to: inspector, isReadOnly: false)
        let container = mount(EditorInspectorSidebar(viewModel: inspector))
        try await settle(container)

        let invalidations = try await countContentInvalidations(in: container) {
            // The scene viewport attaches itself on every document update.
            attach(viewport, to: inspector, isReadOnly: false)
        }

        #expect(invalidations == 0)
        #expect(inspector.decalViewport === viewport)
        #expect(inspector.numericViewport === viewport)
        #expect(inspector.csgPreview === viewport.csgPreview)
    }

    @Test("A document becoming read-only rebuilds the Inspector without the transform preview")
    func readOnlyDocumentDropsTheTransformPreview() async throws {
        let (viewport, inspector) = try selectedSpriteInspector()
        defer { viewport.disconnect() }
        attach(viewport, to: inspector, isReadOnly: false)
        let container = mount(EditorInspectorSidebar(viewModel: inspector))
        try await settle(container)

        let invalidations = try await countContentInvalidations(in: container) {
            attach(viewport, to: inspector, isReadOnly: true)
        }

        #expect(invalidations > 0)
        #expect(inspector.numericViewport == nil)
        #expect(inspector.numericViewportID == nil)
        #expect(inspector.csgReadOnly)
    }

    private func selectedSpriteInspector() throws -> (EditorSceneViewportModel, EditorInspectorSidebarViewModel) {
        var scene = EditorSceneModel.default(projectName: "Inspector viewport")
        _ = scene.addEntity(preset: .sprite)
        let viewport = EditorSceneViewportModel()
        let inspector = EditorInspectorSidebarViewModel()
        viewport.configure(
            sceneContent: try scene.encodedYAML(),
            onSelectionChanged: { inspector.selectEntity($0) },
            onDocumentContentChanged: { _ in }
        )
        #expect(inspector.selectedEntity != nil)
        return (viewport, inspector)
    }

    private func attach(_ viewport: EditorSceneViewportModel, to inspector: EditorInspectorSidebarViewModel, isReadOnly: Bool) {
        inspector.attachSceneViewport(
            decalViewport: viewport,
            numericViewport: isReadOnly ? nil : viewport,
            csgPreview: viewport.csgPreview,
            csgReadOnly: isReadOnly
        )
    }

    private func sceneDocument(_ model: EditorSceneModel) throws -> EditorSceneDocument {
        EditorSceneDocument(
            id: "scene:Main.ascn",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: nil,
            content: try model.encodedYAML(),
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
    }

    private func mount<Content: View>(_ view: Content) -> UIContainerView<Content> {
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 360, height: 700)
        container.bounds.size = container.frame.size
        return container
    }

    private func countContentInvalidations<Content: View>(
        in container: UIContainerView<Content>,
        _ change: () -> Void
    ) async throws -> Int {
        let wasCounting = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = wasCounting }
        UILayoutDebugCounters.reset()
        change()
        try await settle(container)
        return UILayoutDebugCounters.snapshot.contentInvalidations
    }

    /// Observation invalidations are delivered in main-actor tasks after the change.
    private func settle<Content: View>(_ container: UIContainerView<Content>) async throws {
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(1))
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
    }
}
