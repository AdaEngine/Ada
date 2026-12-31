@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@MainActor
@Suite
struct MobileInspectorSelectionTests {
    @Test(arguments: [false, true])
    func hierarchySelectionSurvivesOpeningPropertiesAndEditing(inspect: Bool) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileSelection")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Selection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/WebGolden/SAGAPhysics3D", isDirectory: true)
        try FileManager.default.copyItem(at: fixture, to: root)
        let url = root.appendingPathComponent("Assets/Scenes/Main.ascn")
        func saved() throws -> EditorSceneModel {
            try EditorSceneModel.decode(from: String(contentsOf: url, encoding: .utf8))
        }

        let session = MobileEditorWorkspaceSession()
        try #require(session.openProject(at: root))
        let workbench = try #require(session.workbench)
        let view = MobileEditorWorkspaceView(
            selection: .constant(.scene),
            workspace: session,
            promptDraft: .constant(""),
            isComposerPresented: false,
            pendingAttachments: [],
            chatEvents: [],
            sessionID: "selection",
            previousSession: nil,
            resumePreviousSession: {},
            agentStatus: nil,
            agentActivityState: .idle,
            agentActivityID: nil,
            preparePlay: {},
            onOpenFile: { _ in },
            openPrompt: {},
            openVoice: {},
            embeddedRuntime: nil,
            prepareEmbeddedPlay: {},
            topAccessory: AnyView(EmptyView()),
            inlineComposer: AnyView(EmptyView())
        )
        let container = UIContainerView(
            rootView: view.theme(.mobileStudio).environment(\.userInterfaceIdiom, .phone).ignoresSafeArea(.horizontal)
        )
        container.userInterfaceIdiom = .phone
        container.frame = Rect(x: 0, y: 0, width: 402, height: 720)
        container.bounds.size = container.frame.size
        func update() async {
            for _ in 0..<4 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
        }
        container.layoutIfNeeded()
        await update()

        func tap(_ id: String) async throws {
            let node = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier(id), "\(id)")
            let frame = node.visualAbsoluteFrame()
            let point = Point(frame.midX, frame.midY)
            if inspect {
                let before = try saved().editor?.selectedEntity
                let hit = container.uiHitTest(at: point)
                #expect(hit?.path.contains { $0.accessibilityIdentifier == id } == true)
                #expect(try saved().editor?.selectedEntity == before, "Inspecting a touch target must preserve the hierarchy selection")
            }
            let contact = RID()
            for phase in [TouchEvent.Phase.began, .ended] {
                let event = TouchEvent(
                    window: .empty,
                    location: point,
                    phase: phase,
                    time: Float(Time.absolute),
                    contactID: contact
                )
                container.onTouchesEvent([event])
                await update()
            }
        }

        try await tap("AdaEditor.SceneHierarchy.Select.Floor")
        try #require(try saved().editor?.selectedEntity == "Floor")
        try await tap("AdaEditor.Mobile.Scene.Inspector")
        try #require(session.showsProperties)
        #expect(try saved().editor?.selectedEntity == "Floor", "Properties must preserve the hierarchy selection")
        #expect(session.viewport.selectedEditorID == "Floor")
        let inspector = session.inspector
        try #require(inspector.selectedEntity?.editorID == "Floor")
        let field = try #require(inspector.transformFields.first { $0.field.key == "position" })
        let axis = inspector.transformVectorAxisBinding(field: field, axisIndex: 0)
        func expectPosition(_ expected: Double) throws {
            let scene = try saved()
            for entityID in ["Floor", "Camera"] {
                let entity = try #require(scene.entities.first { $0.id == entityID })
                let transform = try #require(entity.components[EditorBuiltInComponentType.transform])
                let x = field.field.displayValue(in: transform).split(separator: ",").first.flatMap { Double($0) }
                #expect(x == (entityID == "Floor" ? expected : 0))
            }
        }
        axis.wrappedValue = "7.5"
        try expectPosition(7.5)
        try #require(workbench.performDocumentHistory(redo: false))
        try expectPosition(0)
        try #require(workbench.performDocumentHistory(redo: true))
        try expectPosition(7.5)

        // The navigation container consumes 92 points at the top and the
        // workspace consumes the 21-point home indicator below the icon row.
        container.verticalSizeClass = .compact
        container.safeAreaInsets = EdgeInsets(top: 0, leading: 62, bottom: 0, trailing: 62)
        container.frame = Rect(x: 0, y: 0, width: 874, height: 289)
        container.bounds.size = container.frame.size
        await update()
        func checkControls(_ ids: [String]) throws {
            for id in ids {
                let button = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier(id), "\(id)")
                let frame = button.visualAbsoluteFrame()
                #expect(frame.minX >= 62 && frame.maxX <= 812, "\(id) must stay inside the landscape safe area")
                #expect(container.uiHitTest(at: Point(frame.midX, frame.midY))?.path.contains { $0.accessibilityIdentifier == id } == true)
            }
        }
        try checkControls(["AdaEditor.Mobile.Scene.CloseInspector", "AdaUI.TabView.Tab.play"])
        try await tap("AdaEditor.Mobile.Scene.CloseInspector")
        try checkControls(["AdaEditor.Mobile.Scene.AddEntity", "AdaEditor.Mobile.Scene.Inspector"])
        #expect(try saved().editor?.selectedEntity == "Floor")
        try expectPosition(7.5)
    }
}
