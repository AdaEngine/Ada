import AdaEngine
import Foundation
import MCP
import Testing

@testable import AdaEditor

@MainActor
@Suite
struct EditorStarterHumanoidAgentTests {
    @Test func groupedAgentCatalogExposesTheStarterRigOnlyForDesktopBuild() throws {
        let catalog = try EditorCloudToolCatalog.load()
        let request: EditorCloudValue = ["action": "add_humanoid_rig", "arguments": ["expectedRevision": "revision"]]
        let call = try catalog.selection(host: .desktop, planning: false).resolve(name: "editor_scene", input: request)
        #expect(call.legacyName == "editor_scene_add_humanoid_rig")
        #expect(call.approval)
        #expect(try call.legacyArguments()["expectedRevision"].string == "revision")
        for selection in [catalog.selection(host: .desktop, planning: true), catalog.selection(host: .mobile, planning: false)] {
            #expect(throws: (any Error).self) {
                _ = try selection.resolve(name: "editor_scene", input: request)
            }
        }
    }

    @Test func desktopAgentPlacesRevisionedStarterRigsInTheOpenScene() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("StarterHumanoidAgent-\(UUID())")
        let assets = project.appendingPathComponent("GameContent")
        let characters = assets.appendingPathComponent("Characters")
        try FileManager.default.createDirectory(at: characters, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let collision = characters.appendingPathComponent("Mannequin.glb")
        let original = Data("Creator's model".utf8)
        try original.write(to: collision)
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Starter Humanoid Agent", buildSystem: .adaScript), at: project)

        let scenePath = "GameContent/Main.ascn"
        let sceneURL = project.appendingPathComponent(scenePath)
        var scene = EditorSceneModel(scene: .init(id: "main", name: "Main"), entities: [])
        let parent = scene.addEntity(name: "Parent", parentID: nil)
        let content = try scene.encodedYAML()
        try content.write(to: sceneURL, atomically: true, encoding: .utf8)

        let editor = EditorViewModel(project: EditorProjectReference(name: "Starter Humanoid Agent", path: project.path))
        let workbench = editor.workbench
        workbench.configureAnimationAuthoring(projectURL: project, assetsURL: assets)
        let documentID = "scene:\(scenePath)"
        workbench.open(.scene(.init(
            id: documentID,
            title: "Main.ascn",
            relativePath: scenePath,
            absolutePath: sceneURL.path,
            content: content,
            lastSavedContent: content,
            sceneModel: scene,
            isDirty: false,
            loadSummary: .init(entityCount: 1, warnings: [])
        )))
        EditorAgentMCPTools.shared.activate(editor)
        defer {
            EditorAgentMCPTools.shared.deactivate(editor)
            editor.stopProjectFileWatching()
        }

        let tools = try EditorCloudToolHost(projectURL: project).tools()
        let tool = try #require(tools.first { $0.name == "editor_scene_add_humanoid_rig" }, "The desktop agent must advertise the starter rig tool")
        #expect(!tool.readOnly)
        #expect(!EditorCloudToolHost.planTools.contains(tool.name))
        let mobileTools = try EditorCloudToolHost(projectURL: project, mobile: EditorMobileAgentToolService(projectURL: project)).tools()
        #expect(!mobileTools.contains { $0.name == tool.name })
        let revision = EditorAgentSceneToolService.revision(for: content)
        await #expect(throws: (any Error).self) {
            _ = try await tool.invoke(["expectedRevision": "expired"])
        }
        await #expect(throws: (any Error).self) {
            _ = try await tool.invoke(["expectedRevision": .string(revision), "parentID": "missing"])
        }
        #expect(!FileManager.default.fileExists(atPath: assets.appendingPathComponent("Animations").path))
        #expect(workbench.activeSceneDocument?.content == content)

        let first = try await response(tool, ["path": .string(scenePath), "expectedRevision": .string(revision), "parentID": .string(parent.id)])
        let firstID = try #require(first["entityID"])
        let nextRevision = try #require(first["revision"])
        #expect(first["path"] == scenePath)
        #expect(nextRevision != revision)
        #expect(workbench.activeDocumentID == documentID)
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.first(where: { $0.id == firstID })?.parent == parent.id)

        let arguments: EditorCloudValue = ["expectedRevision": .string(nextRevision)]
        async let left = try? response(tool, arguments)
        async let right = try? response(tool, arguments)
        let responses = await [left, right].compactMap { $0 }
        #expect(responses.count == 1)
        let committed = try #require(responses.first)
        let secondID = try #require(committed["entityID"])
        #expect(secondID != firstID)
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.first(where: { $0.id == secondID })?.parent == nil)
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.count == 3)
        #expect(committed["modelPath"] == "GameContent/Characters/Mannequin 2.glb")
        #expect(committed["modelPath"] == first["modelPath"])
        #expect(try Data(contentsOf: collision) == original)

        let firstRig = try #require(first["rigPath"])
        let secondRig = try #require(committed["rigPath"])
        let service = try #require(workbench.animationService)
        let graph = try service.openRig(secondRig).value
        let originalGraph = try service.openRig(firstRig).value
        #expect(graph.id != originalGraph.id)
        #expect(graph.wires == AnimationRigGraph.defaultWires)
        #expect(Set(graph.controls.map(\.id)) == ["leftHand", "rightHand", "leftFoot", "rightFoot"])
        #expect(Set(graph.solver.effectors.filter(\.pinned).map(\.control)) == ["leftFoot", "rightFoot"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: assets.appendingPathComponent("Animations").path).count == 2)

        #expect(workbench.performDocumentHistory(redo: false))
        #expect(workbench.activeSceneDocument?.sceneModel?.entities.count == 2)
        #expect(workbench.performDocumentHistory(redo: true))
        #expect(workbench.saveSceneDocument(id: documentID))
        let reopened = try EditorSceneModel.decode(from: String(contentsOf: sceneURL, encoding: .utf8))
        let source = reopened.entities.first(where: { $0.id == secondID })?.components[EditorBuiltInComponentType.model3DSource]
        #expect(source?["rigGraph"] == .string("@res://" + String(secondRig.dropFirst("GameContent/".count))))
    }

    private func response(_ tool: EditorCloudAgentTool, _ arguments: EditorCloudValue) async throws -> [String: String] {
        let encoded = try await tool.invoke(arguments)
        let result = try JSONDecoder().decode(CallTool.Result.self, from: Data(encoded.utf8))
        guard case let .text(text, _, _)? = result.content.first else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode([String: String].self, from: Data(text.utf8))
    }
}
