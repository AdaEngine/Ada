@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite(.serialized)
struct EditorSceneMeshWorkflowTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneMeshWorkflow")))
        }
    }

    @Test("A nested scene loads GLB collision and shared instance batches without terrain")
    func nestedStaticModelAndGroup() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("SceneMeshWorkflow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        try copyModel("Crate.glb", into: project)

        let modelComponent = EditorBuiltInComponentType.model3DSource
        var room = EditorSceneModel.default(projectName: "Room")
        let floor = room.addEntity(name: "Static Mesh", parentID: nil)
        let props = room.addEntity(name: "Mesh Group", parentID: nil)
        let floorIndex = try #require(room.entities.firstIndex { $0.id == floor.id })
        let propsIndex = try #require(room.entities.firstIndex { $0.id == props.id })
        room.entities[floorIndex].components[modelComponent] = ["source": .string("@res://Crate.glb"), "staticCollision": .string("meshTriangles")]
        let placements = (0..<1_000).map { index in
            SceneMeshPlacement(id: UInt64(index), transform: Transform(position: [Float(index), 0, 0]))
        }
        let placementPayload = try EditorSceneValue.decode(JSONEncoder().encode(placements))
        room.entities[propsIndex].components[modelComponent] = ["source": .string("@res://Crate.glb"), "meshPlacements": placementPayload]
        try room.encodedYAML().write(to: project.appendingPathComponent("Room.ascn"), atomically: true, encoding: .utf8)

        var level = EditorSceneModel.default(projectName: "Warehouse")
        let instance = level.addSceneInstance(parentID: nil)
        let instanceIndex = try #require(level.entities.firstIndex { $0.id == instance.id })
        level.entities[instanceIndex].components[EditorBuiltInComponentType.sceneInstance] = ["scene": .string("@res://Room.ascn")]
        let world = World(name: "Warehouse")
        let result = EditorSceneFileLoader.load(
            content: try level.encodedYAML(),
            into: world,
            loadsScriptableObjects: false,
            loadsPhysicsBodies: false,
            sourceURL: project.appendingPathComponent("Warehouse.ascn"),
            resourceRootURL: project
        )
        #expect(result.warnings.isEmpty, Comment(rawValue: result.warnings.joined(separator: "\n")))
        let collision = try #require(world.getEntityByName("Static Mesh")?.components[SceneMeshCollisionGeometry.self])
        #expect(collision.surface.indices.count >= 3)
        let group = try #require(world.getEntityByName("Mesh Group"))
        let groupRootID = try #require(group.components[Model3DSourceState.self]?.rootEntityID)
        let groupRoot = try #require(world.getEntityByID(groupRootID))
        let batches = groupRoot.children.compactMap { $0.components[Mesh3DInstancesComponent.self] }
        #expect(!batches.isEmpty)
        #expect(batches.allSatisfy { $0.instances.count == 1_000 })
        #expect(group.components[SceneMeshCollisionGeometry.self] == nil)
    }

    @Test("Ineligible GLB collision keeps the ordinary animated model visible")
    func animatedModelRemainsVisible() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("SceneMeshAnimated-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        try copyModel("TestHumanoid.glb", into: project)
        var scene = EditorSceneModel.default(projectName: "Animated model")
        let character = scene.addEntity(name: "Character", parentID: nil)
        let index = try #require(scene.entities.firstIndex { $0.id == character.id })
        scene.entities[index].components[EditorBuiltInComponentType.model3DSource] = [
            "source": .string("@res://TestHumanoid.glb"),
            "staticCollision": .string("meshTriangles"),
        ]
        let world = World(name: "Character preview")
        let result = EditorSceneFileLoader.load(
            content: try scene.encodedYAML(),
            into: world,
            loadsScriptableObjects: false,
            loadsPhysicsBodies: false,
            resourceRootURL: project
        )
        #expect(!result.warnings.isEmpty)
        let runtime = try #require(world.getEntityByName("Character"))
        let state = try #require(runtime.components[Model3DSourceState.self])
        let rootID = try #require(state.rootEntityID)
        #expect(world.getEntityByID(rootID) != nil)
        #expect(runtime.components[SceneMeshCollisionGeometry.self] == nil)
    }

    @Test("Replacing a GLB preserves the option to clear its authored mesh collision")
    func clearCollisionAfterModelReplacement() throws {
        let field = try #require(EditorComponentRegistry.model3DSourceDescriptor.fields.first { $0.key == "staticCollision" })
        let payload: EditorComponentPayload = ["source": .string("@res://replacement.gltf"), "staticCollision": .string("meshTriangles")]
        let replacement = EditorComponentRegistry.modelFieldForInspector(field, in: payload, supportsStaticMeshCollision: true)
        #expect(replacement?.kind == .enumeration(["none"]))
        let noCollision = EditorComponentRegistry.modelFieldForInspector(
            field,
            in: ["source": .string("@res://replacement.gltf")],
            supportsStaticMeshCollision: true
        )
        #expect(noCollision == nil)
    }

    private func copyModel(_ name: String, into project: URL) throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("Tests/AdaEngineTests/Fixtures/SkeletalGardenAssets/\(name)")
        try FileManager.default.copyItem(at: fixture, to: project.appendingPathComponent(name))
    }
}
