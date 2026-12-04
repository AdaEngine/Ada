@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite("Editor window layout scope", .serialized)
struct EditorWindowLayoutScopeTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "EditorWindowLayoutScopeTests")))
        }
    }

    @Test("Selecting an entity does not change the environment of reused scene editor controls")
    func selectionKeepsReusedControlEnvironment() async throws {
        var model = EditorSceneModel.default(projectName: "Layout scope")
        var ids: [String] = []
        for index in 0..<40 {
            ids.append(model.addEntity(name: "Entity \(index)", parentID: nil).id)
        }
        model.selectEntity(ids[0])
        let document = EditorSceneDocument(
            id: "scene:Main.ascn",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: nil,
            content: try model.encodedYAML(),
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
        let viewModel = EditorViewModel()
        viewModel.workbench.openDocuments = [.scene(document)]
        viewModel.workbench.activeDocumentID = document.id
        viewModel.toolStrip.activeRightTool = "inspector"
        let container = UIContainerView(rootView: EditorWindowContentView(project: nil, viewModel: viewModel))
        container.frame = Rect(x: 0, y: 0, width: 1920, height: 1080)
        container.bounds.size = container.frame.size
        try await settle(container)
        let controls = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.SceneViewport.Controls"))
        let environment = controls.environment

        viewModel.workbench.selectSceneEntity(documentID: document.id, entityID: ids[1])
        try await settle(container)

        // The scene editor rebuilds for the new selection. Its reused controls must not see environment changes
        // for equal values; each one marks them for layout. Before value-based snapshots there were 23.
        // The single remaining change is the animation controller an `.animation` modifier hands to new content.
        #expect(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("AdaEditor.SceneViewport.Controls") === controls)
        let versionChanges = Int64(bitPattern: controls.environment.version &- environment.version)
        #expect((0...1).contains(versionChanges))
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
