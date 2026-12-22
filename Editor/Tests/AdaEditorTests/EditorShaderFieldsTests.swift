@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@MainActor
@Suite("Shader assignments")
struct EditorShaderFieldsTests {
    @Test func relativeAssignmentsAndConflicts() throws {
        let field = try #require(EditorComponentRegistry.descriptor(named: EditorBuiltInComponentType.sprite)?.fields.first { $0.key == "shaderPath" })
        let path = "@res://Effects/frost.wesl.canvasmaterial"
        var payload: EditorComponentPayload = [:]
        field.write(path, to: &payload)
        #expect(field.displayValue(in: payload) == path)
        for invalid in ["/tmp/a.canvasmaterial", "@res://../a.canvasmaterial", "@res://a.cameraeffect"] {
            field.write(invalid, to: &payload)
            #expect(field.displayValue(in: payload) == path)
        }
        EditorShaderGraphFields.path.write("@res://Other.shadergraph", to: &payload)
        #expect(payload["graphMaterial"] == nil)
        field.write("", to: &payload)
        #expect(field.displayValue(in: payload).isEmpty)
    }

    @Test func overridesAreIndependentAndTyped() throws {
        let uniform = try JSONDecoder().decode(CanvasProgram.Uniform.self, from: Data(
            #"{"name":"size","kind":"int","hint":"hint_range","bounds":[1,32],"labels":[],"values":[4]}"#.utf8
        ))
        var payload: EditorComponentPayload = [:]
        EditorShaderFields.path(camera: true).write("@res://fx.gdshader.cameraeffect", to: &payload)
        let field = EditorShaderFields.parameter(uniform)
        let original = payload
        field.write("16", to: &payload)
        for invalid in ["0", "33", "nan", "16.2"] { field.write(invalid, to: &payload) }
        #expect(field.displayValue(in: original) == "4")
        #expect(field.displayValue(in: payload) == "16")
        let data = try JSONEncoder().encode(payload)
        #expect(try JSONDecoder().decode(EditorComponentPayload.self, from: data) == payload)
        EditorShaderFields.reset.write("reset", to: &payload)
        #expect(payload == original)
    }

    @Test func spriteMetadataAndIndependentOverrides() throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let root = project.appendingPathComponent("Examples/CanvasShaders/GameAssets")
        var payload: EditorComponentPayload = [:]
        EditorShaderFields.path(camera: false).write("@res://outline.canvasmaterial", to: &payload)
        let fields = EditorShaderFields.parameters(in: payload, root: root, camera: false)
        let color = try #require(fields.first { $0.label == "color" })
        let pattern = try #require(fields.first { $0.label == "pattern" })
        #expect(color.kind == .color)
        #expect(pattern.enumerationLabels["1"] == "Circle")
        #expect(fields.first { $0.label == "inside" }?.kind == .bool)
        let defaults = payload
        color.write("0, 0.25, 1, 0.5", to: &payload)
        pattern.write("1", to: &payload)
        let first = try EditorShaderFields.apply(Sprite(imageMode: .stretch), payload: payload, root: root, preview: false) as? Sprite
        let second = try EditorShaderFields.apply(Sprite(imageMode: .stretch), payload: defaults, root: root, preview: false) as? Sprite
        #expect(first?.canvasMaterial?.value(for: "color") == [0, 0.25, 1, 0.5])
        #expect(second?.canvasMaterial?.value(for: "color") == [1, 1, 1, 1])
        #expect(first?.canvasMaterial?.value(for: "pattern") == [1])
        #expect(throws: CanvasError.unsupportedLayout) {
            _ = try EditorShaderFields.apply(Sprite(imageMode: .fit), payload: payload, root: root, preview: false)
        }
    }

    @Test func staleControlCannotCommitAfterReimport() throws {
        let type = EditorBuiltInComponentType.camera
        let integer = try JSONDecoder().decode(CanvasProgram.Uniform.self, from: Data(
            #"{"name":"size","kind":"int","hint":"hint_range","bounds":[1,32],"labels":[],"values":[4]}"#.utf8
        ))
        let field = EditorShaderFields.parameter(integer)
        let sidebar = EditorInspectorSidebarViewModel()
        var writes = [String]()
        sidebar.updateComponentField = { _, _, value in writes.append(value) }
        let stale = sidebar.componentFieldBinding(typeName: type, field: field)
        var replacement = field
        replacement.shaderRole = .parameter("int", [1, 8], 1)
        let section = EditorInspectorSidebarViewModel.ComponentSection(
            typeName: type,
            displayName: "Camera",
            fields: [.init(typeName: type, field: replacement, value: "4")],
            canRemove: true
        )
        sidebar.selectEntity(.init(
            editorID: "entity",
            name: "Camera",
            componentNames: [type],
            transformFields: [],
            components: [section],
            addableComponents: [],
            hasExplicitGizmo: false
        ))
        stale.wrappedValue = "16"
        #expect(writes.isEmpty)
        let current = sidebar.componentFieldBinding(typeName: type, field: replacement)
        #expect(current.wrappedValue == "4")
        current.wrappedValue = "6"
        #expect(writes == ["6"])
    }

    @Test func cameraPreviewDoesNotChangeExportedSettings() throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let root = project.appendingPathComponent("Examples/CanvasShaders/GameAssets")
        let reference = "@res://pixelate.cameraeffect"
        let draft = try Data(contentsOf: root.appendingPathComponent("grayscale.cameraeffect"))
        var payload: EditorComponentPayload = [:]
        EditorShaderFields.path(camera: true).write(reference, to: &payload)
        let fields = EditorShaderFields.parameters(in: payload, root: root, camera: true)
        let size = try #require(fields.first { $0.label == "pixel_size" })
        size.write("12", to: &payload)
        let url = try #require(EditorShaderPreview.url(reference, root: root))
        let preview = try EditorShaderPreview.$active.withValue([url: draft]) {
            try EditorShaderFields.apply(Camera(), payload: payload, root: root, preview: true) as? Camera
        }
        #expect(preview?.postEffect?.value(for: "amount") == [1])
        let camera = try #require(try EditorShaderFields.apply(Camera(), payload: payload, root: root, preview: false) as? Camera)
        let data = try JSONEncoder().encode(SceneCameraSettings(camera: camera))
        let restored = try JSONDecoder().decode(SceneCameraSettings.self, from: data).makeCamera()
        #expect(restored.postEffect?.value(for: "pixel_size") == [12])
        #expect(restored.postEffect?.value(for: "amount") == nil)

        let type = EditorBuiltInComponentType.camera
        var model = EditorSceneModel(
            scene: .init(id: "1", name: "Test"),
            entities: [.init(id: "2", name: "Camera", enabled: true, components: [type: payload])]
        )
        let program = try CameraPostEffect(data: draft).artifact.program
        #expect(EditorShaderFields.incompatible(in: model, reference: reference, program: program) == ["pixel_size"])
        EditorShaderFields.resetIncompatible(in: &model, reference: reference, program: program)
        #expect(EditorShaderFields.incompatible(in: model, reference: reference, program: program).isEmpty)
        #expect(EditorShaderPreview.url("@res://../escape.cameraeffect", root: root) == nil)
    }
}
