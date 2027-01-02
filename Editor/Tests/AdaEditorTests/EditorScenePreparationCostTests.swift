import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@Suite("Scene preparation cost")
struct EditorScenePreparationCostTests {
    @MainActor
    @Test("Switching files with identical bytes during a drag discards the old gesture")
    func identicalSceneSwitchDuringDrag() throws {
        var scene = EditorSceneModel.default(projectName: "Same")
        let root = try #require(scene.rootEntityID)
        let target = scene.addEntity(name: "Box", parentID: root)
        scene.selectEntity(target.id)
        let source = try scene.encodedYAML()
        let viewport = EditorSceneViewportModel()
        defer { viewport.disconnect() }
        var commits: [String] = []
        func open(_ name: String) {
            viewport.configure(
                sceneContent: source,
                model: scene,
                sourceURL: FileManager.default.temporaryDirectory.appendingPathComponent(name),
                onSelectionChanged: { _ in },
                onDocumentContentChanged: { _ in commits.append(name) }
            )
        }
        open("First.ascn")
        viewport.beginSpatialTransform(editorID: target.id)
        var pose = Transform()
        pose.position.x = 7
        viewport.updateSpatialTransform(pose, editorID: target.id)
        try #require(viewport.indexedEntity(target.id) != target)
        open("First.ascn")
        #expect(viewport.indexedEntity(target.id) != target)
        open("Second.ascn")
        viewport.endSpatialTransform()
        #expect(viewport.sceneModel == scene)
        #expect(viewport.sceneContent == source)
        #expect(commits.isEmpty)
    }

    @MainActor
    @Test("Terrain membership follows the requested hierarchy during group selection")
    func terrainMembership() throws {
        let component = String(reflecting: MeshTerrain3DBinding.self)
        var scene = EditorSceneModel.default(projectName: "Terrain")
        let root = try #require(scene.rootEntityID)
        let leaf = scene.addEntity(name: "Box", parentID: root)
        let viewport = EditorSceneViewportModel()
        defer { viewport.disconnect() }
        viewport.sceneModel = scene
        #expect(viewport.meshTerrainBoundDescendants(of: leaf.id).isEmpty)
        let child = scene.addEntity(name: "Joined", parentID: leaf.id)
        let index = try #require(scene.entities.firstIndex { $0.id == child.id })
        scene.entities[index].components[component] = [:]
        #expect(viewport.meshTerrainBoundDescendants(of: leaf.id, in: scene) == [child.id])
        #expect(viewport.meshTerrainBoundDescendants(of: leaf.id).isEmpty)
        viewport.sceneModel = scene
        #expect(viewport.meshTerrainBoundDescendants(of: root) == [child.id])
        #expect(viewport.meshTerrainBoundDescendants(of: leaf.id) == [child.id])
        scene.entities[index].parent = root
        viewport.sceneModel = scene
        #expect(viewport.meshTerrainBoundDescendants(of: leaf.id).isEmpty)
        scene.entities[index].components[component] = ["enabled": .bool(false)]
        viewport.sceneModel = scene
        #expect(viewport.meshTerrainBoundDescendants(of: root).isEmpty)
    }

    private var transform: EditorComponentPayload {
        [
            "position": .array([.int(-12), .uint(24), .double(0.7)]),
            "rotation": .array([.double(0.3), .int(0), .double(-0.02), .int(1)]),
            "scale": .array([.int(1), .double(1.5), .double(0.00005)]),
        ]
    }

    @Test("Canonical transform vectors have the same decoded values as the component representation")
    func canonicalTransform() throws {
        for value in [EditorSceneValue.double(-1.25), .int(0), .uint(123_456_789), .double(1.7e18)] {
            var payload = transform
            payload["position"] = .array([value, .int(-42), .double(0.375)])
            let dynamic = try EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform
            let reference = try EditorComponentPayloadDecoder.decodeValue(Transform.self, payload: payload)
            #expect(dynamic == reference)
        }
    }

    @Test("Object vectors and extensions still use ordinary component decoding")
    func transformExtensions() throws {
        var payload = transform
        payload["scale"] = .object(["x": .int(1), "y": .int(2), "z": .int(3)])
        payload["plugin"] = .string("preserved")
        let dynamic = try EditorComponentPayloadDecoder.decode(Transform.self, payload: payload) as? Transform
        #expect(dynamic?.scale == Vector3(1, 2, 3))
    }

    @Test("Malformed or out-of-range values are never silently coerced to valid transform components")
    func invalidTransform() {
        for position in [
            EditorSceneValue.null, .array([]), .array([.int(1), .int(2)]),
            .array([.bool(true), .int(0), .int(0)]), .array([.string("1"), .int(0), .int(0)]),
            .array([.double(1e80), .int(1), .int(2)]),
        ] {
            var payload = transform
            payload["position"] = position
            #expect(throws: (any Error).self) {
                try EditorComponentPayloadDecoder.decode(Transform.self, payload: payload)
            }
        }
    }

    @Test("Decoding unrelated component types concurrently keeps the requested concrete type")
    func concurrentDecoding() async throws {
        struct Count: Decodable, Sendable {
            let count: Int
        }
        let payload = transform
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0..<32 {
                group.addTask {
                    if index.isMultiple(of: 2) {
                        var extended = payload
                        extended["metadata"] = .bool(true)
                        return try EditorComponentPayloadDecoder.decode(Transform.self, payload: extended) is Transform
                    }
                    let value = try EditorComponentPayloadDecoder.decode(Count.self, payload: ["count": .int(3)]) as? Count
                    return value?.count == 3
                }
            }
            for try await valid in group { #expect(valid) }
        }
    }
}
