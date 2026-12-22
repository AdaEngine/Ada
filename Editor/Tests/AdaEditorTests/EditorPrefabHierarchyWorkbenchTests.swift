@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite("Prefab hierarchy workbench")
@MainActor
struct EditorPrefabHierarchyWorkbenchTests {
    @Test
    func opensPrefabAndKeepsDirtyExistingTab() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let workbench = fixture.workbench
        let first = try #require(await fixture.open("player"))
        let second = try #require(await fixture.open("display"))
        #expect(first != second)
        #expect(workbench.openDocuments.count == 3)
        #expect(workbench.activeSceneDocument?.id == second)

        workbench.renameSceneEntity(documentID: first, entityID: "entity", name: "Unsaved player")
        let path = fixture.assets.appendingPathComponent("Prefabs/Player.ascn")
        let original = try String(contentsOf: path, encoding: .utf8)
        try original.replacingOccurrences(of: "name: Prefab", with: "name: External").write(to: path, atomically: true, encoding: .utf8)
        #expect(!workbench.saveSceneDocument(id: first))
        #expect(workbench.sceneDocument(id: first)?.errorMessage != nil)
        workbench.splitDocument(id: first)
        workbench.filesBrowserPanes.insert(.secondary)
        workbench.selectDocument(id: fixture.owner.id)
        #expect(try await fixture.open("player-copy") == first)
        #expect(workbench.openDocuments.count == 3)
        #expect(workbench.activeSceneDocument?.id == first)
        #expect(!workbench.filesBrowserPanes.contains(.secondary))
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.first?.name == "Unsaved player")
        #expect(workbench.activeSceneDocument?.isDirty == true)
    }

    @Test(arguments: [true, false])
    func vrSceneListReusesInactiveDirtyTab(prefabFirst: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let workspace = EditorVRWorkspace(store: EditorProjectStore(storageURL: fixture.project.appendingPathComponent("recent.json")))
        workspace.projectURL = fixture.project
        workspace.resourceRootURL = fixture.assets
        try workspace.openScene(at: fixture.parent)
        let parentID = try #require(workspace.document?.id)
        let path = fixture.assets.appendingPathComponent("Prefabs/Player.ascn")
        if prefabFirst {
            try await workspace.openPrefabFromHierarchy(entityID: "player")
        } else {
            try workspace.openScene(at: path)
        }
        let prefabID = try #require(workspace.document?.id)
        #expect(prefabID != parentID)
        workspace.workbench.renameSceneEntity(documentID: prefabID, entityID: "entity", name: "Keep this edit")
        let original = try String(contentsOf: path, encoding: .utf8)
        try original.replacingOccurrences(of: "name: Prefab", with: "name: External").write(to: path, atomically: true, encoding: .utf8)
        #expect(!workspace.workbench.saveSceneDocument(id: prefabID))
        workspace.selectHierarchyScene(id: parentID)
        #expect(!workspace.canChangeProject)
        #expect(throws: EditorVRWorkspaceError.self) { try workspace.openProject(at: fixture.project) }
        try workspace.openScene(at: path)
        #expect(workspace.document?.id == prefabID)
        #expect(workspace.document?.isDirty == true)
        #expect(workspace.document?.sceneModel?.entities.first?.name == "Keep this edit")
        #expect(workspace.workbench.openDocuments.count == 2)
        workspace.selectHierarchyScene(id: parentID)
        try await workspace.openPrefabFromHierarchy(entityID: "player")
        #expect(workspace.document?.id == prefabID)
        #expect(workspace.document?.isDirty == true)
    }

    @Test
    func missingAndExternalPrefabKeepTheParentTab() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(try await fixture.open("floor") == nil)
        #expect(try await fixture.open("self") == fixture.owner.id)
        await #expect(throws: (any Error).self) { try await fixture.open("missing") }
        await #expect(throws: (any Error).self) { try await fixture.open("outside") }
        await #expect(throws: (any Error).self) { try await fixture.open("malformed") }
        #expect(fixture.workbench.openDocuments.count == 1)
        #expect(fixture.workbench.activeSceneDocument?.id == fixture.owner.id)
    }

    @Test
    func colorIsInstanceLocalAndPersistsThroughHistoryAndSave() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let workbench = fixture.workbench
        let id = fixture.owner.id
        workbench.setSceneEntityColor(documentID: id, entityID: "player", color: .green)
        let updated = try #require(workbench.activeSceneDocument?.sceneModel)
        let original = try #require(fixture.owner.sceneModel)
        #expect(updated.hasSameRuntimeContent(as: original))
        let rows = EditorSceneHierarchyModel.visibleItems(for: updated, includesResources: false)
        #expect(rows.first { $0.id == "player" }?.color == .green)
        #expect(rows.first { $0.id == "player-copy" }?.color == nil)
        #expect(rows.first { $0.id == "floor" }?.color == nil)
        #expect(rows.first { $0.id == "floor" }?.prefabSceneReference == nil)
        #expect(workbench.performDocumentHistory(redo: false))
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.first?.hierarchyColor == nil)
        #expect(workbench.performDocumentHistory(redo: true))
        #expect(workbench.saveSceneDocument(id: id))
        let saved = try EditorSceneModel.decode(from: String(contentsOf: fixture.parent, encoding: .utf8))
        #expect(saved.entities.first?.hierarchyColor == "green")
        #expect(saved.entities.first { $0.id == "floor" }?.hierarchyColor == "future-color")
        let prefab = try #require(await fixture.open("player"))
        #expect(workbench.sceneDocument(id: prefab)?.sceneModel?.entities.first?.hierarchyColor == nil)
        workbench.selectDocument(id: id)
        workbench.setSceneEntityColor(documentID: id, entityID: "player", color: nil)
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.first?.hierarchyColor == nil)
    }

    @Test
    func hierarchyButtonsAreDistinctAndRouteThePrefabAction() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "PrefabHierarchy")))
        }
        let fixture = try Fixture()
        defer { fixture.remove() }
        var openID: String?
        var visibilityID: String?
        let container = UIContainerView(
            rootView: EditorSceneHierarchySidebar(
                document: fixture.owner,
                touchSelection: true,
                onSelectEntity: { _ in },
                onToggleEntityExpanded: { _ in },
                onSetEntityEnabled: { id, _ in visibilityID = id },
                onOpenPrefab: { openID = $0 }
            )
        )
        container.frame = Rect(x: 0, y: 0, width: 256, height: 300)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let open = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.OpenPrefab.player")
        let eye = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.Visibility.player")
        let openFrame = try container.uiNode(matching: open).absoluteFrame
        let eyeFrame = try container.uiNode(matching: eye).absoluteFrame
        #expect(openFrame.width >= 44 && openFrame.height >= 44)
        #expect(eyeFrame.width >= 44 && eyeFrame.height >= 44)
        #expect(openFrame.maxX <= eyeFrame.minX)
        _ = try container.uiTapNode(matching: open)
        for _ in 0..<10 where openID == nil { await Task.yield() }
        #expect(openID == "player")
        #expect(visibilityID == nil)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.OpenPrefab.floor")).isEmpty)
    }

    @MainActor
    private struct Fixture {
        let project: URL
        let assets: URL
        let parent: URL
        let owner: EditorSceneDocument
        let workbench: EditorWorkbenchViewModel

        init() throws {
            let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let assets = project.appendingPathComponent("Assets")
            let parent = assets.appendingPathComponent("Playground.ascn")
            let prefabs = assets.appendingPathComponent("Prefabs")
            try FileManager.default.createDirectory(at: prefabs, withIntermediateDirectories: true)
            let source = """
                format: ada.scene
                schemaVersion: 1
                scene: {id: test, name: Test}
                entities:
                  - {id: entity, name: Prefab, enabled: true, components: {}}
                """
            try source.write(to: prefabs.appendingPathComponent("Player.ascn"), atomically: true, encoding: .utf8)
            try source.write(to: prefabs.appendingPathComponent("PlayerDisplay.ascn"), atomically: true, encoding: .utf8)
            try source.write(to: project.appendingPathComponent("Outside.ascn"), atomically: true, encoding: .utf8)
            let malformed = String(repeating: " ", count: 260 * 1_024) + "{"
            try malformed.write(to: prefabs.appendingPathComponent("Malformed.ascn"), atomically: true, encoding: .utf8)
            let scene = """
                format: ada.scene
                schemaVersion: 1
                scene: {id: playground, name: Playground}
                entities:
                  - id: player
                    name: Player
                    enabled: false
                    components:
                      AdaScene.SceneInstance: {scene: '@res://Prefabs/Player.ascn'}
                  - id: player-copy
                    name: Player copy
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: 'Prefabs/Player.ascn'}
                  - id: display
                    name: Display Mannequin
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: '@res://Prefabs/PlayerDisplay.ascn'}
                  - {id: floor, name: Playground Floor, enabled: true, hierarchyColor: future-color, components: {}}
                  - id: self
                    name: Self
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: 'Playground.ascn'}
                  - id: missing
                    name: Missing
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: 'Missing.ascn'}
                  - id: outside
                    name: Outside
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: '../Outside.ascn'}
                  - id: malformed
                    name: Malformed
                    enabled: true
                    components:
                      AdaScene.SceneInstance: {scene: 'Prefabs/Malformed.ascn'}
                """
            try scene.write(to: parent, atomically: true, encoding: .utf8)
            let item = EditorProjectSidebarViewModel.Item(
                id: parent.path,
                disclosure: "",
                icon: "",
                title: parent.lastPathComponent,
                relativePath: "Assets/Playground.ascn",
                level: 0,
                isActive: false,
                isFolder: false,
                kind: .scene
            )
            guard case let .scene(owner) = EditorViewModel.document(for: item) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            self.project = project
            self.assets = assets
            self.parent = parent
            self.owner = owner
            workbench = EditorWorkbenchViewModel(openDocuments: [.scene(owner)], activeDocumentID: owner.id)
        }

        func open(_ entityID: String) async throws -> String? {
            try await workbench.openPrefabScene(documentID: owner.id, entityID: entityID, projectRootURL: project, resourceRootURL: assets)
        }

        func remove() {
            try? FileManager.default.removeItem(at: project)
        }
    }
}
