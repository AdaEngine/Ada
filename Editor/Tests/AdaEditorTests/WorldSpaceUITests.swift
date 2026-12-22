@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@testable import AdaUI
import Foundation
import Math
import Testing

@MainActor
struct WorldSpaceUITests {
    @Test func nativeInspectorBindings() throws {
        let model = EditorInspectorSidebarViewModel()
        let type = EditorBuiltInComponentType.uiComponent
        let paths = ["Sources/UI/Panel.ada", "Sources/UI/Card.ada"]
        model.uiSceneFiles = Dictionary(uniqueKeysWithValues: paths.map { ($0, "/" + $0) })
        model.uiSourceContent = { path in
            if path.hasSuffix("Card.ada") {
                return """
                struct HeroCard: View {
                    var body: some View { Button("Choose") { choose() } }
                }
                """
            }
            return """
            struct HeroPanels: View {
                let lift: Float = 0.4
                var body: some View {
                    SpatialView {
                        Attachment(id: "card") { HeroCard() }.position(x: 0, y: lift, z: 1)
                    }
                }
            }
            """
        }
        let fields = ["kind": "script", "identifier": "HeroPanels", "path": paths[0]].map { key, value in
            EditorInspectorSidebarViewModel.ComponentField(
                typeName: type, field: EditorComponentField(key: key, label: key, kind: .string), value: value
            )
        }
        model.selectEntity(.init(
            editorID: "hero",
            name: "Hero",
            componentNames: [type],
            transformFields: [],
            components: [.init(typeName: type, displayName: "UI", fields: fields, canRemove: true)],
            addableComponents: [],
            gizmo: nil,
            hasExplicitGizmo: false
        ))
        #expect(model.uiBindingSourceIssue(for: type) == nil)
        #expect(model.uiBindingInputs == [UIParameter("lift", type: .number)])
        #expect(model.uiSourceBindings(for: type).actions == [UIActionSignature("choose")])
    }

    @Test func worldSpaceHistory() throws {
        let scene = EditorSceneModel.default(projectName: "History")
        let content = try scene.encodedYAML()
        let document = EditorSceneDocument(
            id: "cards",
            title: "Cards",
            relativePath: "Cards.ascn",
            absolutePath: nil,
            content: content,
            lastSavedContent: content,
            sceneModel: scene,
            errorMessage: nil,
            isDirty: false,
            statusMessage: nil,
            loadSummary: EditorSceneFileLoader.summary(from: content)
        )
        let workbench = EditorWorkbenchViewModel(openDocuments: [.scene(document)], activeDocumentID: document.id)
        workbench.selectSceneEntity(documentID: document.id, entityID: scene.rootEntityID)
        let type = EditorBuiltInComponentType.uiComponent
        workbench.addComponent(typeName: type, toSelectedEntityIn: document.id)
        let mode = try #require(EditorComponentRegistry.descriptor(named: type)?.fields.first { $0.key == "behaviour" })
        let before = try #require(workbench.activeSceneDocument?.content)
        workbench.updateComponentField(typeName: type, field: mode, value: "worldSpace", inSelectedEntityOf: document.id)
        let after = try #require(workbench.activeSceneDocument?.content)
        #expect(after.contains("worldSpace"))
        #expect(workbench.performDocumentHistory(redo: false))
        #expect(workbench.activeSceneDocument?.content == before)
        #expect(workbench.performDocumentHistory(redo: true))
        #expect(workbench.activeSceneDocument?.content == after)
    }

    @Test func persistence() throws {
        var scene = EditorSceneModel.default(projectName: "Panels")
        let card = scene.addEntity(preset: .empty)
        let type = EditorBuiltInComponentType.uiComponent
        scene.addComponent(typeName: type, to: card.id)
        let field = try #require(EditorComponentRegistry.worldUIFields.first { $0.key == "width" })
        scene.updateField(typeName: type, field: field, value: "0.35", in: card.id)
        scene.updateField(typeName: type, field: field, value: "-2", in: card.id)
        let loaded = try EditorSceneModel.decode(from: scene.encodedYAML())
        let owner = try #require(loaded.entities.first { $0.id == card.id })
        #expect(owner.components[type]?["width"] == .double(0.35))
    }

    #if os(macOS) && canImport(SAGAMetal)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_SPATIAL_INSPECTOR_OUTPUT"] != nil))
    func inspectorRendering() async throws {
        let renderer = try EditorUISnapshotRenderer()
        var scene = EditorSceneModel.default(projectName: "Panels")
        let card = scene.addEntity(preset: .empty)
        let type = EditorBuiltInComponentType.uiComponent
        scene.addComponent(typeName: type, to: card.id)
        let index = try #require(scene.entities.firstIndex { $0.id == card.id })
        scene.entities[index].name = "Hero Card"
        scene.entities[index].components[type]?["behaviour"] = .string("worldSpace")
        scene.entities[index].components[type]?["path"] = .string("@res://UI/Card.ui")
        let viewport = EditorSceneViewportModel()
        let inspector = EditorInspectorSidebarViewModel()
        viewport.configure(
            sceneContent: try scene.encodedYAML(),
            onSelectionChanged: { [weak inspector] in inspector?.selectEntity($0) },
            onDocumentContentChanged: { _ in }
        )
        let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 320, height: 1340)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let image = try await renderer.render(container)
        let output = try #require(ProcessInfo.processInfo.environment["ADA_SPATIAL_INSPECTOR_OUTPUT"])
        try image.writePNG(to: URL(fileURLWithPath: output))
    }
    #endif

    @Test func inspectorPayload() throws {
        func read(_ payload: EditorComponentPayload) throws -> UIComponent? {
            try EditorComponentRegistry.decode(typeName: EditorBuiltInComponentType.uiComponent, payload: payload) as? UIComponent
        }
        var fields: EditorComponentPayload = ["path": .string("@res://UI/Card.ui"), "inputs": .string(#"{"title":"Knight"}"#)]
        #expect(try read(fields)?.behaviour == .overlay)
        fields["behaviour"] = .string("worldSpace")
        fields["width"] = .double(0.35)
        fields["billboard"] = .string("camera")
        fields["interactive"] = .bool(false)
        let panel = try #require(try read(fields))
        #expect(panel.placement.width == 0.35)
        #expect(panel.placement.billboard == .camera)
        #expect(!panel.placement.interactive)
        #expect(panel.scriptBindingContext?.value("title") == .string("Knight"))
        fields["width"] = .double(-1)
        #expect(throws: (any Error).self) { try read(fields) }
    }
}
