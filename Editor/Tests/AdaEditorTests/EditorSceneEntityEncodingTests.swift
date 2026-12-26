import Testing

@testable import AdaEditor

@Suite
struct EditorSceneEntityEncodingTests {
    @Test("Windows line breaks survive selection, a transform and a hierarchy edit")
    func windowsSceneEdits() throws {
        let marker = "# " + String(repeating: "neighbor", count: 17_000)
        let source = """
        format: ada.scene
        schemaVersion: 1
        scene: {id: test, name: "Проверка"}
        entities:
        - id: first
          name: One
          enabled: true
          components: {}
          \(marker)
        - id: second
          name: Two
          enabled: true
          components: {}
        editor:
          selectedEntity: first
          expandedEntities: []
        """.replacingOccurrences(of: "\n", with: "\r\n")
        var model = try EditorSceneModel.decode(from: source)
        model.selectEntity("second")
        let selection = try model.encodedYAML(updatingEditorStateIn: source)
        #expect(EditorSceneModel.onlyEditorStateChanged(from: source, to: selection))
        model.entities[1].components["Transform"] = ["position": .array([.int(4), .int(3)])]
        let moved = try model.encodedYAML(updatingTransformOf: "second", in: selection)
        #expect(try EditorSceneModel.decode(from: moved) == model)
        let old = model
        model.entities[1].enabled = false
        let toggled = try model.encodedYAML(updatingEntitiesFrom: old, in: moved)
        #expect(try EditorSceneModel.decode(from: toggled) == model)
        for edited in [selection, moved, toggled] {
            let retained = edited.contains(marker)
            #expect(retained)
            let hasBareLineBreak = edited.replacingOccurrences(of: "\r\n", with: "").utf8.contains(0x0a)
            #expect(!hasBareLineBreak)
        }
    }

    @Test("Transform edits verify their target and keep unrelated YAML sections", arguments: [0, 1, 2])
    func transformBlock(_ index: Int) throws {
        let marker = "# " + String(repeating: "neighbor", count: 17_000)
        let source = """
        format: ada.scene
        schemaVersion: 1
        scene: {id: test, name: "Проверка"}
        entities:
        - id: first
          name: One
          enabled: true
          components: {}
        - id: next
          name: Two
          enabled: true
          components: {}
        - id: last
          name: Three
          enabled: true
          components: {}
        editor:
          selectedEntity: next
          expandedEntities: []
          \(marker)
        """
        var model = try EditorSceneModel.decode(from: source)
        let id = model.entities[index].id
        let coordinate = Double(Float(0.16))
        model.entities[index].components["Transform"] = ["position": .array([.double(coordinate), .double(0)])]
        let result = try model.encodedYAML(updatingTransformOf: id, in: source)
        #expect(result.hasSuffix(marker))
        #expect(try EditorSceneModel.decode(from: result) == model)

        // A different source order or a cross-entity alias cannot be patched by index.
        let reordered = source.replacingOccurrences(of: "- id: \(id)\n", with: "- id: unexpected\n")
        let repaired = try model.encodedYAML(updatingTransformOf: id, in: reordered)
        #expect(try EditorSceneModel.decode(from: repaired) == model)
        let linked = source.replacingOccurrences(of: "One", with: "&name One").replacingOccurrences(of: "Two", with: "*name")
        #expect(EditorSceneYAMLSections(linked) == nil)
    }

    @Test
    func generatedJSONRemainsJSONThroughSelectionAndEntityEdits() throws {
        let content = """
        {
          "format": "ada.scene", "schemaVersion": 1,
          "scene": {"id": "fixture", "name": "Generated"},
          "entities": [{"id": "object", "name": "Object", "enabled": true, "components": {}}]
        }
        """
        let original = try EditorSceneModel.decode(from: content)
        var selected = original
        selected.selectEntity("object")
        let selectedContent = try selected.encodedYAML(updatingEditorStateIn: content)
        #expect(selectedContent.first == "{")
        #expect(EditorSceneModel.onlyEditorStateChanged(from: content, to: selectedContent))

        var edited = selected
        let hidObject = edited.setEntityEnabled("object", isEnabled: false)
        #expect(hidObject)
        let editedContent = try edited.encodedYAML(updatingEntitiesFrom: selected, in: selectedContent)
        #expect(editedContent.first == "{")
        #expect(!EditorSceneModel.onlyEditorStateChanged(from: selectedContent, to: editedContent))
        #expect(try EditorSceneModel.decode(from: editedContent) == edited)
    }

    @Test
    func flowYAMLCanKeepNonFiniteComponentValues() throws {
        let source = """
        {"format": ada.scene, "schemaVersion": 1, "scene": {id: example, name: Example},
         "entities": [{id: object, name: Object, enabled: true, components: {Example.Payload: {value: .inf}}}]}
        """
        let original = try EditorSceneModel.decode(from: source)
        var edited = original
        let hidObject = edited.setEntityEnabled("object", isEnabled: false)
        #expect(hidObject)
        let output = try edited.encodedYAML(updatingEntitiesFrom: original, in: source)
        #expect(output.first != "{")
        #expect(try EditorSceneModel.decode(from: output) == edited)
    }

    @Test
    func largeSceneWithEditorStateBeforeEntitiesRoundTrips() throws {
        let payload = String(repeating: "x", count: 1_100_000)
        let source = """
        format: ada.scene
        schemaVersion: 1
        scene:
          id: fixture-scene
          name: Fixture scene
        editor:
          selectedEntity: retained-object
          expandedEntities: []
        entities:
        - id: retained-object
          name: Retained object
          enabled: true
          components:
            Example.Payload:
              raw: "\(payload)"
        """
        let original = try EditorSceneModel.decode(from: source)
        var edited = original
        edited.selectEntity(nil)
        let output = try edited.encodedYAML(updatingEntitiesFrom: original, in: source)

        #expect(output.split(separator: "\n").filter { $0 == "editor:" }.count == 1)
        #expect(try EditorSceneModel.decode(from: output) == edited)
    }

    @Test
    func largeSceneEditsRetainUntouchedYAMLBlocks() throws {
        let payload = String(repeating: "x", count: 1_100_000)
        let source = """
        format: ada.scene
        schemaVersion: 1
        scene:
          id: fixture-scene
          name: Fixture scene
        entities:
        - id: original-parent
          name: Original parent
          enabled: true
          components: {}
        - id: edited-object
          name: Edited object
          enabled: true
          parent: original-parent
          components: {}
        - id: retained-object
          name: Retained object
          enabled: true
          components:
            Example.Payload:
              raw: "\(payload)" # original formatting
        editor:
          selectedEntity: edited-object
          expandedEntities: [original-parent]
        """
        let original = try EditorSceneModel.decode(from: source)
        var edited = original
        let target = edited.addEntity(name: "New parent", parentID: nil)
        let hidObject = edited.setEntityEnabled("edited-object", isEnabled: false)
        let movedObject = edited.reparentEntity("edited-object", to: target.id)
        #expect(hidObject)
        #expect(movedObject)
        let output = try edited.encodedYAML(updatingEntitiesFrom: original, in: source)

        #expect(output.contains("# original formatting"))
        #expect(try EditorSceneModel.decode(from: output) == edited)
    }
}
