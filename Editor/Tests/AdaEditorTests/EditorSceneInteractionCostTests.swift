@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Observation
import Synchronization
import Testing

@testable import AdaEditor

@Suite("Scene interaction costs", .serialized)
@MainActor
struct EditorSceneInteractionCostTests {
    @Test func selectionReusesOriginalJSON() throws {
        var model = EditorSceneModel.default(projectName: "Quoted } { \"editor\"")
        let root = try #require(model.rootEntityID)
        _ = model.addEntity(name: "Child", parentID: root)
        model.editor = nil
        let json = try #require(String(data: JSONEncoder().encode(model), encoding: .utf8))
        let sentinel = #""extra" : {"editor":[{"escaped":"\"}"}]},"#
        let content = "{" + sentinel + json.dropFirst()
        model = try EditorSceneModel.decode(from: content)
        model.selectEntity(root)
        let first = try model.encodedYAML(updatingEditorStateIn: content)
        #expect(first.contains(sentinel))
        #expect(try EditorSceneModel.decode(from: first) == model)
        model.toggleEntityExpanded(root)
        let next = try model.encodedYAML(updatingEditorStateIn: first)
        #expect(next.contains(sentinel))
        #expect(try EditorSceneModel.decode(from: next) == model)
        #expect(EditorSceneModel.onlyEditorStateChanged(from: first, to: next))
    }

    @Test func flowYAMLSelectionPreservesComponentNumberTypes() throws {
        let content = """
        {"format": "ada.scene", "schemaVersion": 1, "scene": {"id": "m", "name": "m"},
         "entities": [{"id": "x", "name": "x", "enabled": true, "components": {"C": {"v": 1.0}}}],
         "editor": {expandedEntities: []}}
        """
        var model = try EditorSceneModel.decode(from: content)
        model.selectEntity("x")
        let encoded = try model.encodedYAML(updatingEditorStateIn: content)
        #expect(try EditorSceneModel.decode(from: encoded) == model)
    }

    @Test func movingUnrelatedEntityRetainsMeshGroups() throws {
        let viewport = EditorSceneViewportModel()
        let world = World(name: "Preview")
        try prepareDrag(viewport, world: world, groups: 1, objects: 4, placements: 3)
        let start = try #require(viewport.transformGizmo()).screenOrigin + Vector2(40, 0)
        try #require(viewport.beginTransformDragIfNeeded(at: start, button: .left))
        let changes = ChangeFlag()
        let root = try #require(viewport.sceneModel?.rootEntityID)
        let matrix = try #require(viewport.previewMatrix(for: root))
        let selected = try #require(viewport.selectedEditorID)
        _ = try #require(viewport.previewMatrix(for: selected))
        withObservationTracking {
            _ = viewport.meshEditing.groups
        } onChange: {
            changes.mark()
        }
        try #require(viewport.updateTransformDrag(to: start + Vector2(15, 0)))
        #expect(!changes.changed)
        #expect(viewport.previewMatrices[root] == matrix)
        #expect(viewport.previewMatrices[selected] == nil)
        #expect(viewport.meshEditing.groups.first?.placements.count == 3)
        viewport.endTransformDrag(cancelled: true)
        withExtendedLifetime(world) {}
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_PERF_SCENE_INTERACTIONS"] == "1"))
    func benchmarkTransform() throws {
        for groups in [1, 100] {
            let viewport = EditorSceneViewportModel()
            let world = World(name: "Editor drag benchmark")
            try prepareDrag(viewport, world: world, groups: groups, objects: 5_000, placements: 1_000)
            let start = try #require(viewport.transformGizmo()).screenOrigin + Vector2(40, 0)
            try #require(viewport.beginTransformDragIfNeeded(at: start, button: .left))
            try #require(viewport.updateTransformDrag(to: start + Vector2(10, 0)))
            for run in 0..<3 {
                let elapsed = ContinuousClock().measure {
                    for sample in 0..<12 {
                        _ = viewport.updateTransformDrag(to: start + Vector2(Float(20 + sample), 0))
                    }
                }
                print("SCENE_PERF drag groups=\(groups) samples=12 run=\(run) elapsed=\(elapsed)")
            }
            viewport.endTransformDrag(cancelled: true)
            withExtendedLifetime(world) {}
        }
    }

    private func prepareDrag(_ viewport: EditorSceneViewportModel, world: World, groups: Int, objects: Int, placements: Int) throws {
        var scene = EditorSceneModel.default(projectName: "Drag")
        let root = try #require(scene.rootEntityID)
        for group in 0..<groups {
            let id = scene.addEntity(name: "Brushes \(group)", parentID: root).id
            let index = try #require(scene.entities.firstIndex { $0.id == id })
            scene.entities[index].components[EditorCSGScene.groupType] = ["version": .int(1)]
            _ = scene.addCSGBox(to: id)
        }
        let mesh = scene.addEntity(name: "Mesh", parentID: root)
        let index = try #require(scene.entities.firstIndex { $0.id == mesh.id })
        let values = (0..<placements).map { SceneMeshPlacement(id: UInt64($0), transform: Transform(position: [Float($0), 0, 0])) }
        let payload = try EditorSceneValue.decode(JSONEncoder().encode(values))
        scene.entities[index].components[EditorBuiltInComponentType.model3DSource] = ["source": .string("@res://Crate.glb"), "meshPlacements": payload]
        let selected = scene.addEntity(name: "Target", parentID: root)
        scene.selectEntity(selected.id)
        for number in 0..<objects {
            var entity = selected
            entity.id = "fixture-\(number)"
            scene.entities.append(entity)
        }
        let content = try #require(String(data: JSONEncoder().encode(scene), encoding: .utf8))
        viewport.configure(sceneContent: content, model: scene, onSelectionChanged: { _ in }, onDocumentContentChanged: { _ in })
        viewport.world = world
        viewport.csgPreview.refresh(scene, viewport: viewport)
        viewport.twoDZoom = 1
        viewport.setViewportSize(Size(width: 640, height: 400))
    }

    private final class ChangeFlag: Sendable {
        private let storage = Mutex(false)
        var changed: Bool { storage.withLock { $0 } }
        func mark() { storage.withLock { $0 = true } }
    }
}
