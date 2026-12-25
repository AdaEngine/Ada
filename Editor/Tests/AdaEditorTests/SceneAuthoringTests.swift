import AdaEngine
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite struct SceneAuthoringTests {
    @Test func effectTimelineLeavesActiveCamerasAlone() {
        let sequence = EditorCinematicSequence(name: "Rain")
        #expect(sequence.sample(at: 1, fallbackCamera: "untouched") == nil)
    }

    @Test func outgoingKeyControlsMotionAndLens() throws {
        var sequence = EditorCinematicSequence(name: "Wheel", duration: 4)
        sequence.poses = [
            .init(camera: "camera", time: 0, position: .zero, rotation: .identity, fieldOfView: 40),
            .init(camera: "camera", time: 4, position: Vector3(8, 0, 0), rotation: .identity, fieldOfView: 80)
        ]
        let data = try JSONEncoder().encode(sequence)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var keys = try #require(object["poses"] as? [[String: Any]])
        for (curve, x, fov) in [("hold", Float.zero, Float(40)), ("smooth", 1.25, 46.25), ("linear", 2, 50)] {
            keys[0]["interpolation"] = curve
            object["poses"] = keys
            let restored = try JSONDecoder().decode(EditorCinematicSequence.self, from: JSONSerialization.data(withJSONObject: object))
            let key = try #require(restored.sample(at: 1)?.pose)
            #expect(key.position.x == x)
            #expect(key.fieldOfView == fov)
            #expect(restored.sample(at: 4)?.pose?.position.x == 8)
        }
    }

    @Test func preserveFramingAndIgnoreTyreSpin() throws {
        var sequence = EditorCinematicSequence(name: "Wheel", duration: 4)
        sequence.poses = [.init(camera: "lens", time: 0, position: Vector3(3, 4, 5), rotation: .identity)]
        let hub = Transform(rotation: Quat(x: 1, y: 0, z: 0, w: 0), position: [1, 2, 3]).matrix
        func matrix(_ id: String) -> Transform3D? { id == "hub" ? hub : .identity }
        try sequence.rebind("lens", parent: nil, to: .init(target: "hub", orientation: "body"), matrix: matrix)
        #expect(sequence.poses.first?.position == [2, 2, 2])
        #expect(sequence.poses.first?.rotation == .identity)
        try sequence.rebind("lens", parent: nil, to: nil, matrix: matrix)
        #expect(sequence.poses.first?.position == [3, 4, 5])
    }

    @Test func emissionEdgesOnlyFireOnce() {
        let keys = [
            SceneEmissionKey(entity: "spray", time: 1, rate: 10, size: 1, burst: 8),
            SceneEmissionKey(entity: "spray", time: 3, rate: 30, size: 2)
        ]
        let sample = SceneEmissionKey.sample(keys, entity: "spray", at: 2, after: 0)
        #expect(sample?.rate == 20)
        #expect(sample?.size == 1.5)
        #expect(sample?.burst == 8)
        #expect(SceneEmissionKey.sample(keys, entity: "spray", at: 2, after: 2)?.burst == 0)
        #expect(SceneEmissionKey.sample(keys, entity: "spray", at: 1, after: nil)?.burst == 0)
    }

    @Test @MainActor func sceneRoundTrip() throws {
        var model = try EditorSceneModel.decode(from: "format: ada.scene\nschemaVersion: 1\nscene: {id: test, name: Test}\nentities: []\n")
        let camera = model.addEntity(template: .camera3D, parentID: nil)
        let emitter = model.addEntity(template: .emitter3D, parentID: nil)
        var sequence = EditorCinematicSequence(name: "Camera")
        sequence.poses = [.init(camera: camera.id, time: 0, position: .zero, rotation: .identity)]
        sequence.emissions = [.init(entity: emitter.id, time: 1, rate: 100, size: 0.1)]
        try sequence.validate(in: model)
        model.cinematics = [sequence]
        let restored = try EditorSceneModel.decode(from: model.encodedYAML())
        #expect(restored.cinematics == model.cinematics)
        sequence.follows = [camera.id: .init(target: camera.id)]
        #expect(throws: EditorCinematicSequence.Failure.self) { try sequence.validate(in: model) }
    }

    @Test func movingReferenceAndClipPlacement() throws {
        var sequence = EditorCinematicSequence(name: "Mounted", duration: 12)
        sequence.poses = [
            .init(camera: "lens", time: 0, position: [1, 0, 0], rotation: .identity),
            .init(camera: "lens", time: 4, position: [9, 0, 0], rotation: .identity)
        ]
        sequence.cuts = [.init(camera: "lens", time: 0)]
        try sequence.rebind("lens", parent: nil, to: .init(target: "hub"), sample: { _, time in
            Transform(position: [Float(time * 2), 0, 0]).matrix
        })
        #expect(sequence.poses[1].position.x == 1)
        try sequence.retime(camera: "lens", start: 5, length: 3)
        #expect(sequence.cuts.first?.time == 5)
        #expect(sequence.poses.last?.time == 8)
        #expect(throws: EditorCinematicSequence.Failure.self) { try sequence.retime(camera: "lens", start: 5, length: 9) }
        #expect(sequence.poses.last?.time == 8)
    }
}

extension SceneAuthoringTests {
    @MainActor @Test func switchingToCameraDisarmsTerrain() {
        let viewport = EditorSceneViewportModel()
        var model = EditorSceneModel.default(projectName: "Blank")
        let camera = model.addEntity(name: "Lens", parentID: nil).id
        viewport.sceneModel = model
        viewport.createTerrain()
        let ground = viewport.selectedEditorID
        viewport.setTerrainEditing(true)
        viewport.terrainEditing.radius = 7
        #expect(viewport.terrainEditing.usesBrush)
        viewport.selectedEditorID = camera
        #expect(!viewport.terrainEditing.usesBrush)
        viewport.selectedEditorID = ground
        #expect(!viewport.terrainEditing.isEnabled)
        viewport.setTerrainEditing(true)
        #expect(viewport.terrainEditing.radius == 7)
    }
}
