@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite
struct EditorSceneMeshAuthoringTests {
    @Test("Scene mesh settings survive authoring and native model encoding")
    func portableModelSettings() throws {
        let component = EditorBuiltInComponentType.model3DSource
        var scene = EditorSceneModel.default(projectName: "Warehouse")
        let crate = scene.addEntity(preset: .empty)
        let rocks = scene.addEntity(preset: .empty)
        let crateIndex = try #require(scene.entities.firstIndex { $0.id == crate.id })
        let rocksIndex = try #require(scene.entities.firstIndex { $0.id == rocks.id })
        scene.entities[crateIndex].components[component] = [
            "source": .string("@res://Models/Crate.glb"),
            "staticCollision": .string("meshTriangles"),
        ]
        scene.entities[rocksIndex].components[component] = [
            "source": .string("@res://Models/Rock.glb"),
            "meshPlacements": .array([]),
        ]

        let restored = try EditorSceneModel.decode(from: scene.encodedYAML())
        let cratePayload = try #require(restored.entities.first { $0.id == crate.id }?.components[component])
        let rocksPayload = try #require(restored.entities.first { $0.id == rocks.id }?.components[component])
        let descriptor = EditorComponentRegistry.model3DSourceDescriptor
        let crateSource = try #require(try descriptor.decode(cratePayload) as? Model3DSource)
        let rocksSource = try #require(try descriptor.decode(rocksPayload) as? Model3DSource)
        let crateData = try JSONEncoder().encode(crateSource)
        let rocksData = try JSONEncoder().encode(rocksSource)
        let crateObject = try #require(JSONSerialization.jsonObject(with: crateData) as? [String: Any])
        let rocksObject = try #require(JSONSerialization.jsonObject(with: rocksData) as? [String: Any])
        #expect(crateObject["staticCollision"] as? String == "meshTriangles")
        #expect((rocksObject["meshPlacements"] as? [Int])?.isEmpty == true)
        #expect(crateObject["meshPlacements"] == nil)
        #expect(try JSONDecoder().decode(Model3DSource.self, from: crateData) == crateSource)
        #expect(try JSONDecoder().decode(Model3DSource.self, from: rocksData) == rocksSource)
    }
}
