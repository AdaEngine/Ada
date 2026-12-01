@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

/// The Environment 3D look preset row writes preset values in one edit and reports Custom after manual changes.
@MainActor
@Suite("Environment 3D look presets")
struct EditorEnvironment3DLookPresetTests {
    private let typeName = EditorBuiltInComponentType.environment3D

    private func sceneWithEnvironment() -> (EditorSceneModel, String) {
        var model = EditorSceneModel(scene: .init(id: "look-presets", name: "Look Presets"), entities: [])
        let entity = model.addEntity(name: "Camera")
        model.addComponent(typeName: typeName, to: entity.id)
        return (model, entity.id)
    }

    private func fields(_ payload: EditorComponentPayload) throws -> [EditorInspectorSidebarViewModel.ComponentField] {
        let descriptor = try #require(EditorComponentRegistry.descriptor(named: typeName))
        return descriptor.fields.map { .init(typeName: typeName, field: $0, value: $0.displayValue(in: payload)) }
    }

    @Test func defaultEnvironmentShowsNeutral() {
        #expect(EditorEnvironment3DLookPreset.displayedValue(EditorComponentRegistry.defaultPayload(for: typeName)) == "neutral")
    }

    @Test func choosingFilmicWritesOwnedValuesAndKeepsOthers() throws {
        var (model, entityID) = sceneWithEnvironment()
        model.updateField(typeName: typeName, field: try #require(fieldNamed("postProcess.colorGrading.saturation")), value: "1.4", in: entityID)

        model.updateField(typeName: typeName, field: EditorEnvironment3DLookPreset.field, value: "filmic", in: entityID)

        let payload = try #require(model.entities.first { $0.id == entityID }?.components[typeName])
        let root = EditorSceneValue.object(payload)
        #expect(root.value(at: ["postProcess", "bloom", "isEnabled"]) == .bool(true))
        #expect(root.value(at: ["postProcess", "autoExposure", "isEnabled"]) == .bool(true))
        #expect(root.value(at: ["postProcess", "vignette", "intensity"])?.doubleValue.map { abs($0 - 0.4) < 1e-4 } == true)
        #expect(root.value(at: ["postProcess", "colorGrading", "saturation"])?.doubleValue == 1.4)
        #expect(payload[EditorEnvironment3DLookPreset.fieldKey] == nil)
        #expect(EditorEnvironment3DLookPreset.displayedValue(payload) == "filmic")
    }

    @Test func editingAnOwnedFieldShowsCustom() throws {
        var (model, entityID) = sceneWithEnvironment()
        model.updateField(typeName: typeName, field: EditorEnvironment3DLookPreset.field, value: "filmic", in: entityID)
        model.updateField(typeName: typeName, field: try #require(fieldNamed("postProcess.bloom.intensity")), value: "0.55", in: entityID)

        let payload = try #require(model.entities.first { $0.id == entityID }?.components[typeName])
        #expect(EditorEnvironment3DLookPreset.displayedValue(payload) == "custom")
        #expect(EditorEnvironment3DLookPreset.displayedValue(fields: try fields(payload)) == "custom")
    }

    @Test func inspectorFieldsReportTheAppliedPreset() throws {
        var payload = EditorComponentRegistry.defaultPayload(for: typeName)
        EditorEnvironment3DLookPreset.apply(.filmic, to: &payload)
        #expect(EditorEnvironment3DLookPreset.displayedValue(fields: try fields(payload)) == "filmic")
    }

    @Test func reselectingTheShownPresetIsNotAnEdit() throws {
        var payload = EditorComponentRegistry.defaultPayload(for: typeName)
        EditorEnvironment3DLookPreset.apply(.filmic, to: &payload)
        let viewModel = EditorInspectorSidebarViewModel()
        var writes: [String] = []
        viewModel.updateComponentField = { _, field, value in writes.append("\(field.key)=\(value)") }
        viewModel.selectEntity(
            EditorInspectorSidebarViewModel.SelectedEntity(
                editorID: "camera",
                name: "Camera",
                componentNames: [typeName],
                transformFields: [],
                components: [.init(typeName: typeName, displayName: "Environment 3D", fields: try fields(payload), canRemove: true)],
                addableComponents: [],
                hasExplicitGizmo: false
            )
        )

        let binding = viewModel.environmentLookPresetBinding()
        #expect(binding.wrappedValue == "filmic")
        binding.wrappedValue = "filmic"
        binding.wrappedValue = "custom"
        binding.wrappedValue = "neutral"

        #expect(writes == ["lookPreset=neutral"])
    }

    @Test func newCamera3DStartsWithTheFilmicLook() throws {
        var model = EditorSceneModel(scene: .init(id: "look-presets", name: "Look Presets"), entities: [])
        let camera = model.addEntity(template: EditorSceneEntityTemplate.camera3D, parentID: nil)
        let environment = try #require(camera.components[typeName])
        #expect(EditorEnvironment3DLookPreset.displayedValue(environment) == "filmic")

        var expected = EditorComponentRegistry.defaultPayload(for: typeName)
        EditorEnvironment3DLookPreset.apply(.filmic, to: &expected)
        #expect(environment == expected)

        let camera2D = model.addEntity(template: EditorSceneEntityTemplate.camera2D, parentID: nil)
        #expect(camera2D.components[typeName] == nil)
    }

    private func fieldNamed(_ key: String) -> EditorComponentField? {
        EditorComponentRegistry.descriptor(named: typeName)?.fields.first { $0.key == key }
    }
}
