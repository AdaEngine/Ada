@_spi(Internal) import AdaApp
@_spi(AdaEngine) import AdaEngine
import Testing

@testable import AdaEditor

@Suite("Desktop inspector component cards")
struct EditorInspectorComponentCardTests {
    @Test(.enabled(if: AdaEngineStyleLayoutSpec.usesCompactWorkspace))
    @MainActor func desktopComponentCardsShowBuiltInAndCustomEditors() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
        let transform = try #require(EditorComponentRegistry.descriptor(named: EditorBuiltInComponentType.transform))
        let customType = "Example.CustomComponent"
        let field = try #require(transform.fields.first)
        let customField = EditorInspectorSidebarViewModel.ComponentField(
            typeName: customType,
            field: field,
            value: field.displayValue(in: transform.makeDefaultPayload())
        )
        let inspector = EditorInspectorSidebarViewModel()
        inspector.selectEntity(
            .init(
                editorID: "cards",
                name: "Cards",
                componentNames: [],
                transformFields: [],
                components: [
                    .init(typeName: transform.typeName, displayName: transform.displayName, fields: [], canRemove: false),
                    .init(typeName: customType, displayName: "Custom Component", fields: [customField], canRemove: true)
                ],
                addableComponents: [],
                gizmo: nil,
                hasExplicitGizmo: false
            )
        )
        let container = UIContainerView(rootView: EditorInspectorSidebar(viewModel: inspector))
        container.frame = Rect(x: 0, y: 0, width: 250, height: 900)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let requiredCard = UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.ComponentCard.\(transform.typeName)")
        let customCard = UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.ComponentCard.\(customType)")
        let header = UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.ToggleComponent.\(customType)")
        let remove = UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.RemoveComponent.\(customType)")
        let requiredRemove = UINodeSelector.accessibilityIdentifier("AdaEditor.Inspector.RemoveComponent.\(transform.typeName)")
        #expect(!container.uiFindNodes(matching: requiredCard).isEmpty)
        let expanded = try #require(container.uiFindNodes(matching: customCard).first)
        #expect(!container.uiFindNodes(matching: remove).isEmpty)
        #expect(container.uiFindNodes(matching: requiredRemove).isEmpty)
        _ = try container.uiTapNode(matching: header)
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(1))
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
        let collapsed = try #require(container.uiFindNodes(matching: customCard).first)
        #expect(collapsed.frame.height < expanded.frame.height)
        #expect(!container.uiFindNodes(matching: remove).isEmpty)
    }
}
