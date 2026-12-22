import Testing

@testable import AdaEditor

@Suite("Prefab hierarchy")
struct EditorPrefabHierarchyTests {
    @Test(arguments: [
        """
        format: ada.scene
        schemaVersion: 1
        scene: {id: test, name: Test}
        entities:
          - id: player
            name: Player
            enabled: true
            hierarchyColor: purple
            components: {}
        """,
        """
        {
          "format": "ada.scene",
          "schemaVersion": 1,
          "scene": {"id": "test", "name": "Test"},
          "entities": [{"id": "player", "name": "Player", "enabled": true, "hierarchyColor": "purple", "components": {}}]
        }
        """,
    ])
    func sceneSerializationKeepsHierarchyColor(_ source: String) throws {
        let model = try EditorSceneModel.decode(from: source)
        let saved = try model.encodedYAML(updatingEntitiesFrom: model, in: source)
        #expect(saved.contains("hierarchyColor"))
        #expect(saved.contains("purple"))
    }
}
