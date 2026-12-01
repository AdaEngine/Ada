import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite @MainActor
struct EditorStarterHumanoidResourceTests {
    @Test func placingARigUnderAParentCreatesOneSceneEditAndReopensTheBinding() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("StarterHumanoid-\(UUID().uuidString)")
        let assets = project.appendingPathComponent("GameContent")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let sceneURL = assets.appendingPathComponent("Main.ascn")
        var model = EditorSceneModel(scene: .init(id: "main", name: "Main"), entities: [])
        let parent = model.addEntity(name: "Parent", parentID: nil)
        let content = try model.encodedYAML()
        try content.write(to: sceneURL, atomically: true, encoding: .utf8)

        let workbench = EditorWorkbenchViewModel()
        workbench.configureAnimationAuthoring(projectURL: project, assetsURL: assets)
        let document = EditorSceneDocument(
            id: "scene:GameContent/Main.ascn",
            title: "Main.ascn",
            relativePath: "GameContent/Main.ascn",
            absolutePath: sceneURL.path,
            content: content,
            lastSavedContent: content,
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: 1, warnings: [])
        )
        workbench.openDocuments = [.scene(document)]
        let sceneID = "scene:GameContent/Main.ascn"
        workbench.selectDocument(id: sceneID)
        await workbench.addStarterHumanoid(documentID: sceneID, parentID: parent.id, template: .humanoidRig)
        let placedModel = try #require(workbench.sceneDocument(id: sceneID)?.sceneModel)
        let child = try #require(placedModel.entities.first(where: { $0.id != parent.id }))
        let payload = try #require(child.components[EditorBuiltInComponentType.model3DSource])
        #expect(child.parent == parent.id)
        #expect(placedModel.editor?.selectedEntity == child.id)
        #expect(payload["source"] == .string("@res://Characters/Mannequin.glb"))
        #expect(payload["rigGraph"] == .string("@res://Animations/Humanoid Rig.rig3d"))
        #expect(workbench.activeDocumentID == "asset:GameContent/Animations/Humanoid Rig.rig3d")
        workbench.selectDocument(id: sceneID)
        #expect(workbench.performDocumentHistory(redo: false))
        #expect(workbench.sceneDocument(id: sceneID)?.sceneModel?.entities.count == 1)
        #expect(workbench.performDocumentHistory(redo: true))
        #expect(workbench.saveSceneDocument(id: sceneID))
        let reopened = try EditorSceneModel.decode(from: String(contentsOf: sceneURL, encoding: .utf8))
        #expect(reopened.entities.first(where: { $0.id == child.id })?.components[EditorBuiltInComponentType.model3DSource] == payload)
    }

    @Test func bothTemplatesShareTheModelAndEveryRigOwnsItsControls() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("StarterHumanoid-\(UUID().uuidString)")
        let assets = project.appendingPathComponent("GameContent")
        let characters = assets.appendingPathComponent("Characters")
        try FileManager.default.createDirectory(at: characters, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let collision = characters.appendingPathComponent("Mannequin.glb")
        let original = Data("Creator's model".utf8)
        try original.write(to: collision)

        let service = EditorAnimationAuthoringService(projectURL: project, assetsURL: assets)
        let character = try await service.prepareStarterHumanoid(rigged: false)
        let first = try await service.prepareStarterHumanoid(rigged: true)
        let second = try await service.prepareStarterHumanoid(rigged: true)

        #expect(try Data(contentsOf: collision) == original)
        #expect(character.payload["source"] == .string("@res://Characters/Mannequin 2.glb"))
        #expect(first.payload["source"] == character.payload["source"])
        #expect(second.payload["source"] == character.payload["source"])
        #expect(character.rigPath == nil)
        let firstPath = try #require(first.rigPath)
        let secondPath = try #require(second.rigPath)
        #expect(firstPath != secondPath)

        let rig = try service.openRig(firstPath).value
        let otherRig = try service.openRig(secondPath).value
        #expect(rig.id != otherRig.id)
        #expect(rig.binding.sourceAsset == "GameContent/Characters/Mannequin 2.glb")
        #expect(rig.wires == AnimationRigGraph.defaultWires)
        #expect(rig.binding.nodes.first(where: { $0.id == rig.solver.root })?.name == "pelvis")
        #expect(Set(rig.solver.effectors.filter(\.pinned).map(\.control)) == ["leftFoot", "rightFoot"])
        #expect(Set(rig.controls.map(\.id)) == ["leftHand", "rightHand", "leftFoot", "rightFoot"])

        try FileManager.default.moveItem(at: collision, to: characters.appendingPathComponent("Creator.glb"))
        let third = try await service.prepareStarterHumanoid(rigged: false)
        #expect(third.payload["source"] == character.payload["source"])
        #expect(!FileManager.default.fileExists(atPath: collision.path))
    }

    @Test func anInvalidBundledModelLeavesTheAssetRootEmpty() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("StarterHumanoid-\(UUID().uuidString)")
        let assets = project.appendingPathComponent("GameContent")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let resource = project.appendingPathComponent("Invalid.glb")
        try Data("invalid model".utf8).write(to: resource)
        let service = EditorAnimationAuthoringService(projectURL: project, assetsURL: assets)

        await #expect(throws: (any Error).self) {
            _ = try await service.prepareStarterHumanoid(rigged: true, resource: resource)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: assets.path).isEmpty)
    }
}
