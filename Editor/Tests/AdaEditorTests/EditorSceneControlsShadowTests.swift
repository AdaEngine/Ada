@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@Suite("Scene controls shadow")
@MainActor
struct EditorSceneControlsShadowTests {
    @Test("A narrow viewport shows one shortcut tooltip for the hovered tool")
    func narrowTooltips() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneTooltips")))
        }
        let size = Size(width: 210, height: 360)
        let container = UIContainerView(rootView: EditorSceneViewportControls(
            activeTool: .translate,
            displayMode: .threeD,
            isPlaying: false,
            size: size,
            onPlay: {},
            onSelectDisplayMode: { _ in },
            onSelectTool: { _ in },
            onStop: {}
        ).theme(.adaEditor))
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()

        let prefix = "AdaEditor.SceneViewport.Control."
        let select = try container.uiNode(matching: .accessibilityIdentifier(prefix + "Select")).absoluteFrame
        let move = try container.uiNode(matching: .accessibilityIdentifier(prefix + "Move")).absoluteFrame
        let selectCenter = Point(select.midX, select.midY)
        let moveCenter = Point(move.midX, move.midY)
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: selectCenter, phase: .began, modifierKeys: [], time: 0))
        container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: selectCenter, phase: .ended, modifierKeys: [], time: 1))
        container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: moveCenter, phase: .changed, modifierKeys: [], time: 2))
        for _ in 0..<4 {
            await Task.yield()
            container.layoutIfNeeded()
        }
        _ = try container.uiNode(matching: .accessibilityIdentifier(prefix + "Move.Tooltip"))
        #expect((try? container.uiNode(matching: .accessibilityIdentifier(prefix + "Select.Tooltip"))) == nil)
    }

    @Test("Capsule shadow records a shader effect and compiles its shader")
    func shadowShaderCompiles() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "SceneControlsShadow")))
        }
        let controls = EditorSceneViewportControls(
            activeTool: .translate,
            displayMode: .threeD,
            isPlaying: false,
            size: Size(width: 900, height: 500),
            onPlay: {},
            onSelectDisplayMode: { _ in },
            onSelectTool: { _ in },
            onStop: {}
        )
        let effects = shadowEffects(in: controls.theme(.adaEditor))
        let material: Material
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            #expect(effects.isEmpty)
            let pill = CapsuleShape().fill(Color.black)
                .shadow(color: .black.opacity(0.38), radius: 9, x: 0, y: 5, shape: .capsule)
                .frame(width: 180, height: 38)
            material = try #require(shadowEffects(in: pill).first)
        } else {
            material = try #require(effects.first)
        }
        let shader = try material.makeShaderModule(defines: [])
        #expect(shader.getShader(for: .vertex)?.entryPoint == "ui_shadow_vertex")
    }

    private func shadowEffects<Content: View>(in view: Content) -> [Material] {
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 900, height: 500)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        let context = UIGraphicsContext()
        container.draw(with: context)
        return context.getDrawCommands().compactMap { command in
            guard case let .drawShaderEffect(_, material) = command else {
                return nil
            }
            return material
        }
    }
}
