@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@MainActor
struct EditorAgentSceneDropTests {
    @Test("An invalidated draft cannot receive the old drag or reparent on release")
    func invalidatedDrop() {
        let drop = EditorAgentSceneDrop()
        let prompt = UUID()
        let source = EditorAgentSceneDrop.Source(documentID: "scene", entityID: "wall")
        let point = Point(120, 40)
        var inserted = false
        drop.registerPrompt(id: prompt, frame: { Rect(x: 100, y: 20, width: 100, height: 80) }) { _ in inserted = true }
        drop.begin(source: source)
        drop.update(source: source, at: point)
        #expect(drop.targetedPromptID == prompt)

        drop.invalidateDraft()
        drop.update(source: source, at: point)
        #expect(drop.targetedPromptID == nil)
        #expect(drop.finish(source: source, at: point) { scene(path: "A.ascn") })
        #expect(!inserted)

        drop.begin(source: source)
        drop.update(source: source, at: point)
        drop.unregisterPrompt(id: prompt)
        #expect(drop.finish(source: source, at: point) { scene(path: "A.ascn") })
        #expect(!inserted)
    }

    @Test("Only the confirmed release inside a visible prompt inserts a scene reference")
    func releaseAndCancellation() {
        let drop = EditorAgentSceneDrop()
        let prompt = UUID()
        let source = EditorAgentSceneDrop.Source(documentID: "scene", entityID: "wall")
        let inside = Point(120, 40)
        let outside = Point(50, 40)
        var inserted: [EditorAgentSceneContext] = []
        drop.registerPrompt(id: prompt, frame: { Rect(x: 100, y: 20, width: 100, height: 80) }) { inserted.append($0) }
        drop.begin(source: source)
        drop.update(source: source, at: inside)
        #expect(!drop.finish(source: source, at: outside) { scene(path: "A.ascn") })
        drop.begin(source: source)
        drop.update(source: source, at: inside)
        drop.cancel(source: source)
        #expect(!drop.finish(source: source, at: inside) { scene(path: "A.ascn") })
        #expect(inserted.isEmpty)

        drop.begin(source: source)
        drop.update(source: source, at: outside)
        #expect(drop.finish(source: source, at: inside) { scene(path: "A.ascn") })
        #expect(inserted.map(\.sceneRelativePath) == ["A.ascn"])
        #expect(drop.targetedPromptID == nil)
    }

    @Test("Closing a source scene disarms the old drag and a new drag can start from the same entity")
    func invalidatedSource() {
        let drop = EditorAgentSceneDrop()
        let prompt = UUID()
        let source = EditorAgentSceneDrop.Source(documentID: "scene", entityID: "wall")
        let location = Point(120, 40)
        var insertions = 0
        drop.registerPrompt(id: prompt, frame: { Rect(x: 100, y: 20, width: 100, height: 80) }) { _ in insertions += 1 }
        drop.begin(source: source)
        drop.update(source: source, at: location)
        #expect(drop.targetedPromptID == prompt)
        drop.invalidateSource(documentID: source.documentID)
        drop.update(source: source, at: location)
        #expect(drop.targetedPromptID == nil)
        #expect(drop.finish(source: source, at: location) { scene(path: "A.ascn") })
        #expect(insertions == 0)

        drop.begin(source: source)
        drop.update(source: source, at: location)
        #expect(drop.finish(source: source, at: location) { scene(path: "A.ascn") })
        #expect(insertions == 1)
    }

    @Test("Scene identity keeps distinct objects with the same entity ID and moves a repeated chip")
    func repeatedSceneReference() {
        var draft = EditorAgentInlineDraft()
        var text = ""
        for path in ["A.ascn", "B.ascn", "A.ascn"] {
            let end = text.count
            _ = draft.insert(.scene(scene(path: path)), replacing: end..<end, in: &text)
        }
        let references = draft.orderedItems(in: text).compactMap(\.scene)
        #expect(references.map(\.sceneRelativePath) == ["B.ascn", "A.ascn"])
        #expect(references.map(\.selectedEntityID) == ["wall", "wall"])
    }

    @Test("Hierarchy reparenting requires a real row at the release point")
    func hierarchyReleaseRequiresRow() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "HierarchyDropTests")))
        }
        var model = EditorSceneModel.default(projectName: "Hierarchy")
        let rootID = model.rootEntityID
        let child = model.addEntity(name: "Child", parentID: rootID)
        let parent = model.addEntity(name: "Parent", parentID: rootID)
        #expect(model.canReparentEntity(child.id, to: parent.id))
        let document = EditorSceneDocument(
            id: "drop-scene",
            title: "Main.ascn",
            relativePath: "Main.ascn",
            absolutePath: nil,
            content: try model.encodedYAML(),
            sceneModel: model,
            isDirty: false,
            loadSummary: .init(entityCount: model.entities.count, warnings: [])
        )
        var reparented: [String] = []
        var selected: String?
        let container = UIContainerView(rootView: EditorSceneHierarchySidebar(
            document: document,
            presentation: .embedded,
            onSelectEntity: { selected = $0 },
            onToggleEntityExpanded: { _ in },
            onReparentEntity: { child, parent in reparented = [child, parent] },
            sceneDrop: EditorAgentSceneDrop()
        ))
        container.frame = Rect(x: 0, y: 0, width: 320, height: 500)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let from = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.Select.\(child.id)")).absoluteFrame
        let to = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.Select.\(parent.id)")).absoluteFrame
        let start = Point(from.midX, from.maxY - 2)
        let hover = Point(to.midX, to.midY)

        for release in [Point(to.midX, 460), Point(to.midX, to.minY + 2)] {
            for (phase, location) in [(MouseEvent.Phase.began, start), (.changed, hover), (.ended, release)] {
                container.onMouseEvent(MouseEvent(window: .empty, button: .left, mousePosition: location, phase: phase, modifierKeys: [], time: 0))
                container.layoutIfNeeded()
            }
            if release.y == 460 {
                #expect(reparented.isEmpty)
            } else {
                #expect(reparented == [child.id, parent.id])
            }
            #expect(selected == nil)
        }
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.Select.\(child.id)"))
        #expect(selected == child.id)
    }

    private func scene(path: String) -> EditorAgentSceneContext {
        EditorAgentSceneContext(
            sceneTitle: path,
            sceneRelativePath: path,
            selectedEntityID: "wall",
            selectedEntityName: "Wall",
            parentID: nil,
            componentNames: [],
            entityYAML: ""
        )
    }
}
