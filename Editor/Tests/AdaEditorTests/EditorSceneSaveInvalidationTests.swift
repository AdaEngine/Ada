@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Foundation
import Observation
import Synchronization
import Testing

@testable import AdaEditor

/// Counts use the process-wide `UILayoutDebugCounters`, so these tests require serial execution, as in CI.
@MainActor
@Suite("Scene save invalidation", .serialized)
struct EditorSceneSaveInvalidationTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneSaveInvalidationTests")))
        }
    }

    @Test("Saving the active scene rebuilds only the saved-state views of the editor window")
    func savingRebuildsOnlyTheTabStrip() async throws {
        let fixture = try SceneFixture()
        defer { fixture.remove() }
        // Slow headless frames would otherwise let the autosave run inside the measured window.
        let viewModel = EditorViewModel(autosaveDelay: .seconds(3600))
        viewModel.workbench.openDocuments = [.scene(fixture.document)]
        viewModel.workbench.activeDocumentID = fixture.document.id
        viewModel.toolStrip.activeRightTool = "inspector"
        let container = mount(EditorView(project: nil, viewModel: viewModel).theme(.adaEditor), width: 1280, height: 800)
        try await settle(container)
        // Selection is persisted in the scene, so it leaves the document dirty, like the edit before an autosave.
        viewModel.workbench.selectSceneEntity(documentID: fixture.document.id, entityID: fixture.secondID)
        try await settle(container)
        #expect(viewModel.workbench.activeSceneDocument?.isDirty == true)
        #expect(tabTitles(in: container).contains("Main.ascn *"))

        let invalidations = try await countContentInvalidations(in: container) {
            #expect(viewModel.workbench.saveSceneDocument(id: fixture.document.id))
        }

        #expect(viewModel.workbench.activeSceneDocument?.isDirty == false)
        #expect(tabTitles(in: container).contains("Main.ascn"))
        #expect(!tabTitles(in: container).contains("Main.ascn *"))
        // Only the tab strip displays the saved state of a scene (about 20 small nodes). Before saves bypassed
        // `openDocuments`, a save rebuilt 141 nodes across the scene editor, hierarchy, viewport and Inspector.
        #expect(invalidations <= 30)
    }

    @Test("A viewport edit made after a save keeps the saved content of the scene")
    func viewportEditAfterSaveKeepsSavedContent() throws {
        let fixture = try SceneFixture()
        defer { fixture.remove() }
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(fixture.document)], activeDocumentID: fixture.document.id)
        workbench.renameSceneEntity(documentID: fixture.document.id, entityID: fixture.secondID, name: "Renamed before save")
        // The viewport received this document when it last rendered: after the edit, before the save.
        let rendered = try #require(workbench.activeSceneDocument)
        try #require(workbench.saveActiveDocument())

        var model = try #require(rendered.sceneModel)
        _ = model.renameEntity(fixture.secondID, to: "Renamed after save")
        var edit = rendered
        edit.content = try model.encodedYAML()
        edit.sceneModel = model
        edit.isDirty = true
        workbench.applySceneViewportEdit(edit, base: rendered)

        #expect(workbench.saveActiveDocument())
        let saved = try EditorSceneModel.decode(from: String(contentsOf: fixture.url, encoding: .utf8))
        #expect(saved.entities.contains { $0.name == "Renamed after save" })
    }

    @Test("A failed save after a successful one still updates views of the open documents")
    func failedSaveUpdatesOpenDocuments() throws {
        let fixture = try SceneFixture()
        defer { fixture.remove() }
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(fixture.document)], activeDocumentID: fixture.document.id)
        let saveState = workbench.saveState(for: fixture.document.id)
        workbench.renameSceneEntity(documentID: fixture.document.id, entityID: fixture.secondID, name: "Saved")
        #expect(saveState.isDirty)
        try #require(workbench.saveActiveDocument())
        #expect(!saveState.isDirty)

        workbench.renameSceneEntity(documentID: fixture.document.id, entityID: fixture.secondID, name: "Changed on disk")
        try "external".write(to: fixture.url, atomically: true, encoding: .utf8)
        let openDocumentsChanged = Mutex(false)
        withObservationTracking {
            _ = workbench.openDocuments
        } onChange: {
            openDocumentsChanged.withLock { $0 = true }
        }

        #expect(!workbench.saveActiveDocument())
        #expect(openDocumentsChanged.withLock { $0 })
        #expect(workbench.activeSceneDocument?.errorMessage != nil)
        #expect(saveState.isDirty)
    }

    private struct SceneFixture {
        let url: URL
        let document: EditorSceneDocument
        let secondID: String

        init() throws {
            var model = EditorSceneModel.default(projectName: "Scene save")
            let first = model.addEntity(name: "First", parentID: nil)
            let second = model.addEntity(name: "Second", parentID: nil)
            model.selectEntity(first.id)
            let content = try model.encodedYAML()
            url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ascn")
            try content.write(to: url, atomically: true, encoding: .utf8)
            secondID = second.id
            document = EditorSceneDocument(
                id: "scene:Main.ascn",
                title: "Main.ascn",
                relativePath: "Main.ascn",
                absolutePath: url.path,
                content: content,
                lastSavedContent: content,
                sceneModel: model,
                isDirty: false,
                loadSummary: .init(entityCount: model.entities.count, warnings: [])
            )
        }

        func remove() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func tabTitles<Content: View>(in container: UIContainerView<Content>) -> [String] {
        container.viewTree.rootNode.uiCollectNodes { $0 is TextViewNode }
            .compactMap { ($0 as? TextViewNode)?.selectableText }
            .filter { $0.hasPrefix("Main.ascn") }
    }

    private func mount<Content: View>(_ view: Content, width: Float, height: Float) -> UIContainerView<Content> {
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: width, height: height)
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
