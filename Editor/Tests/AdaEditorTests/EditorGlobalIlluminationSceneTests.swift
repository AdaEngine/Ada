@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

/// Ada Studio has no global illumination controls yet, so a scene must keep the authored values.
@MainActor
@Suite("Global illumination scene settings")
struct EditorGlobalIlluminationSceneTests {
    private let environment = EditorBuiltInComponentType.environment3D
    private let occluder = String(reflecting: GlobalIlluminationOccluder3D.self)

    private var scene: String {
        """
        format: ada.scene
        schemaVersion: 1
        scene:
          id: global-illumination
          name: Global illumination
        entities:
        - id: camera
          name: Camera
          enabled: true
          components:
            \(environment):
              globalIllumination: dynamic
              globalIlluminationDebugView: skyVisibility
        - id: glass
          name: Glass
          enabled: true
          components:
            \(occluder):
              isOccluder: false
        """
    }

    private func payload(_ model: EditorSceneModel, entity: String, type: String) throws -> EditorComponentPayload {
        try #require(model.entities.first { $0.id == entity }?.components[type])
    }

    @Test("Loading, editing and saving a scene keeps the lighting choice and the occluder opt-out")
    func savingKeepsTheAuthoredValues() throws {
        EditorComponentRegistry.registerBuiltIns()
        let original = try EditorSceneModel.decode(from: scene)
        var edited = original
        let hidGlass = edited.setEntityEnabled("glass", isEnabled: false)
        #expect(hidGlass)
        let field = try #require(
            EditorComponentRegistry.descriptor(named: environment)?.fields.first { $0.key == "postProcess.bloom.intensity" }
        )
        edited.updateField(typeName: environment, field: field, value: "0.5", in: "camera")

        let saved = try EditorSceneModel.decode(from: try edited.encodedYAML(updatingEntitiesFrom: original, in: scene))

        let settings = try payload(saved, entity: "camera", type: environment)
        #expect(settings["globalIllumination"]?.stringValue == "dynamic")
        #expect(settings["globalIlluminationDebugView"]?.stringValue == "skyVisibility")
        #expect(try payload(saved, entity: "glass", type: occluder)["isOccluder"] == .bool(false))
    }

    @Test("The scene Studio runs receives the lighting choice and the occluder opt-out")
    func runtimeComponentsReceiveTheAuthoredValues() throws {
        EditorComponentRegistry.registerBuiltIns()
        let model = try EditorSceneModel.decode(from: scene)

        let environmentComponent = try EditorComponentRegistry.decode(
            typeName: environment,
            payload: try payload(model, entity: "camera", type: environment)
        )
        let occluderComponent = try EditorComponentRegistry.decode(
            typeName: occluder,
            payload: try payload(model, entity: "glass", type: occluder)
        )

        let settings = try #require(environmentComponent as? Environment3D)
        #expect(settings.globalIllumination == .dynamic)
        #expect(settings.globalIlluminationDebugView == .skyVisibility)
        #expect((occluderComponent as? GlobalIlluminationOccluder3D)?.isOccluder == false)
    }
}
