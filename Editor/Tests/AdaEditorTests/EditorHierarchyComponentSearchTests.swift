@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@MainActor
@Suite(.serialized)
struct EditorHierarchyComponentSearchTests {
    @Test
    func localizedComponentAndExactTypeSearchPreserveTheScene() throws {
        RuntimeTypeRegistry.registerComponent(Sprite.self, names: ["Sprite"])
        var scene = EditorSceneModel.default(projectName: "Search")
        let root = try #require(scene.rootEntityID)
        let wall = scene.addEntity(name: "South Wall", parentID: root)
        let flags = scene.addEntity(name: "Flags", parentID: root)
        let notes = scene.addEntity(name: "Sprite Notes", parentID: root)
        let animator = scene.addEntity(name: "Animation", parentID: root)
        let legacySprite = scene.addEntity(name: "Old flags", parentID: root)
        let decal = String(reflecting: Decal3DSource.self)
        let sprite = EditorBuiltInComponentType.sprite
        let custom = "Game.FootstepEmitter"
        let wallIndex = try #require(scene.entities.firstIndex { $0.id == wall.id })
        let flagsIndex = try #require(scene.entities.firstIndex { $0.id == flags.id })
        let animatorIndex = try #require(scene.entities.firstIndex { $0.id == animator.id })
        let legacyIndex = try #require(scene.entities.firstIndex { $0.id == legacySprite.id })
        scene.entities[legacyIndex].components["Sprite"] = [:]
        scene.entities[wallIndex].components[decal] = ["example": .string("private.png")]
        scene.entities[wallIndex].components[custom] = [:]
        scene.entities[wallIndex].enabled = false
        scene.entities[flagsIndex].components[sprite] = [:]
        scene.entities[animatorIndex].components["Game.SpriteAnimator"] = [:]
        scene.editor?.expandedEntities = []
        let before = scene
        let localize: (String) -> String = { L10n.catalog.string($0, language: .russian) }

        let decals = EditorSceneHierarchyModel.visibleItems(for: scene, query: "ДЕКАЛЬ", includesResources: false, localize: localize)
        #expect(decals.map(\.id) == [root, wall.id])
        #expect(decals.first?.isSearchContext == true)
        #expect(decals.last?.isSearchContext == false)
        #expect(decals.last?.matchedComponentLabel == "Декали")
        #expect(decals.last?.isEnabled == false)
        let sprites = EditorSceneHierarchyModel.visibleItems(for: scene, query: "sprite", includesResources: false)
        #expect(sprites.map(\.id) == [root, flags.id, notes.id, animator.id, legacySprite.id])
        #expect(sprites.first { $0.id == notes.id }?.matchedComponentLabel == nil)
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, componentType: sprite).map(\.id) == [root, flags.id, legacySprite.id])
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, query: "wall", componentType: sprite).isEmpty)
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, query: "wall", componentType: decal).map(\.id) == [root, wall.id])
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, query: "footstep").map(\.id) == [root, wall.id])
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, query: "private.png").isEmpty)
        var choices = EditorSceneHierarchyModel.componentChoices(for: scene).map(\.id)
        #expect(choices.contains(custom))
        #expect(choices.filter { $0 == sprite || $0 == "Sprite" } == [sprite])
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, query: "   ").map(\.id) == [root])
        #expect(scene == before)

        scene.entities[wallIndex].components[decal] = nil
        choices = EditorSceneHierarchyModel.componentChoices(for: scene).map(\.id)
        #expect(!choices.contains(decal))
        #expect(EditorSceneHierarchyModel.visibleItems(for: scene, componentType: decal).isEmpty)
    }

    @Test
    func touchPickerFitsCompactHierarchy() throws {
        let fixture = try Fixture()
        let container = fixture.makeContainer(touch: true, height: 124)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.Components"))
        advance(container)
        let field = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.ComponentSearch"))
        let choice = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.Component." + EditorBuiltInComponentType.camera))
        #expect(field.absoluteFrame.height >= 44)
        #expect(choice.absoluteFrame.height >= 44)
        #expect(choice.absoluteFrame.maxY <= 124)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.CloseComponents"))
        advance(container)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.SceneHierarchy.ComponentPicker")).isEmpty)
    }

    @Test
    func desktopPickerDismissesWhenFocusLeaves() async throws {
        let fixture = try Fixture()
        let container = fixture.makeContainer(touch: false, height: 430)
        let trigger = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.Components")
        let picker = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.ComponentPicker")
        let mainSearch = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.Search")
        let componentSearch = UINodeSelector.accessibilityIdentifier("AdaEditor.SceneHierarchy.ComponentSearch")
        _ = try container.uiTapNode(matching: trigger)
        advance(container)
        _ = try container.uiFocusNode(matching: componentSearch)
        _ = try container.uiFocusNode(matching: mainSearch)
        for _ in 0..<4 {
            await Task.yield()
            advance(container)
        }
        #expect(container.uiFindNodes(matching: picker).isEmpty)
        #expect(try container.uiNode(matching: mainSearch).isFocused)

        _ = try container.uiTapNode(matching: trigger)
        advance(container)
        _ = try container.uiFocusNode(matching: componentSearch)
        _ = try container.uiTapNode(matching: trigger)
        advance(container)
        #expect(container.uiFindNodes(matching: picker).isEmpty)
    }

    @Test
    func hierarchyComponentPickerAppliesExactTypeAndClearsIt() throws {
        let fixture = try Fixture()
        var openedEntity: String?
        let container = fixture.makeContainer(touch: true, height: 260) { openedEntity = $0 }
        let prefix = "AdaEditor.SceneHierarchy."
        let trigger = UINodeSelector.accessibilityIdentifier(prefix + "Components")
        let buttonBounds = try container.uiNode(matching: trigger).absoluteFrame
        #expect(buttonBounds.width >= 44 && buttonBounds.height >= 44)
        _ = try container.uiTapNode(matching: trigger)
        advance(container)
        let field = UINodeSelector.accessibilityIdentifier(prefix + "ComponentSearch")
        _ = try container.uiFocusNode(matching: field)
        container.onTextInputEvent(.init(window: .empty, text: "sprite", action: .insert, time: 0))
        advance(container)
        #expect(container.uiFindNodes(matching: .accessibilityIdentifier(prefix + "Component." + EditorBuiltInComponentType.camera)).isEmpty)
        container.onKeyEvent(.init(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 1, isRepeated: false))
        advance(container)

        let clear = UINodeSelector.accessibilityIdentifier(prefix + "ClearComponent")
        let revealNotes = UINodeSelector.accessibilityIdentifier(prefix + "Select." + fixture.notesID)
        #expect(container.uiFindNodes(matching: revealNotes).isEmpty)
        let flags = UINodeSelector.accessibilityIdentifier(prefix + "Select." + fixture.flagsID)
        #expect(try container.uiNode(matching: flags).absoluteFrame.maxY <= 260)
        _ = try container.uiTapNode(matching: flags)
        #expect(openedEntity == fixture.flagsID)
        _ = try container.uiTapNode(matching: clear)
        advance(container)
        #expect(!container.uiFindNodes(matching: revealNotes).isEmpty)
    }

    private func advance(_ container: UIContainerView<Host>) {
        container.update(1.0 / 60)
        container.layoutIfNeeded()
    }

    private struct Host: View {
        let sidebar: EditorSceneHierarchySidebar
        var body: some View { sidebar.theme(.adaEditor) }
    }

    @MainActor
    private struct Fixture {
        let document: EditorSceneDocument
        let flagsID: String
        let notesID: String

        init() throws {
            if unsafe RenderEngine.shared == nil {
                unsafe RenderEngine.configurations.preferredBackend = .headless
                RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "HierarchySearchTests")))
            }
            var model = EditorSceneModel.default(projectName: "Search")
            let parent = try #require(model.rootEntityID)
            let flags = model.addEntity(name: "Flags", parentID: parent)
            let notes = model.addEntity(name: "Sprite Notes", parentID: parent)
            flagsID = flags.id
            notesID = notes.id
            let flagsIndex = try #require(model.entities.firstIndex { $0.id == flags.id })
            let notesIndex = try #require(model.entities.firstIndex { $0.id == notes.id })
            model.entities[flagsIndex].components[EditorBuiltInComponentType.sprite] = [:]
            model.entities[notesIndex].components[EditorBuiltInComponentType.camera] = [:]
            model.editor?.expandedEntities = [parent]
            let content = try model.encodedYAML()
            document = EditorSceneDocument(
                id: "scene:search",
                title: "Search.ascn",
                relativePath: "Search.ascn",
                absolutePath: nil,
                content: content,
                lastSavedContent: content,
                sceneModel: model,
                errorMessage: nil,
                isDirty: false,
                statusMessage: nil,
                loadSummary: EditorSceneFileLoader.summary(from: content)
            )
        }

        func makeContainer(touch: Bool, height: Float, select: @escaping (String) -> Void = { _ in }) -> UIContainerView<Host> {
            let container = UIContainerView(
                rootView: Host(sidebar: EditorSceneHierarchySidebar(
                    document: document,
                    presentation: .embedded,
                    touchSelection: touch,
                    onSelectEntity: select,
                    onToggleEntityExpanded: { _ in }
                ))
            )
            container.frame = Rect(x: 0, y: 0, width: 290, height: height)
            container.bounds.size = container.frame.size
            container.layoutIfNeeded()
            return container
        }
    }
}
