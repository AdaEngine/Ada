@_spi(AdaEngine) import AdaEngine
import AdaInput
@_spi(Internal) import AdaUI
import Observation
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

    @Test("Viewport help follows hover below the header and disappears on exit")
    func viewportHeaderHelp() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "ViewportHelp")))
        }
        let size = Size(width: 350, height: 160)
        let container = UIContainerView(rootView: VStack(spacing: 0) {
            EditorViewportToolbar(height: 32) { _ in
                HStack(spacing: 8) {
                    EditorSceneToolbarButton(title: "Meshes", symbol: "\u{E9FE}", identifier: "Meshes") {}
                    EditorSceneToolbarButton(title: "Terrain", symbol: "\u{E564}", identifier: "Terrain") {}
                }
            }
            Spacer()
        }.theme(.adaEditor))
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()
        container.update(1 / 60)
        func hover(_ point: Point) async {
            container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: point, phase: .changed, modifierKeys: [], time: 2))
            for _ in 0..<4 {
                await Task.yield()
                container.layoutIfNeeded()
                container.update(1 / 60)
            }
        }
        for id in ["Meshes", "Terrain"] {
            let frame = try container.uiNode(matching: .accessibilityIdentifier(id)).absoluteFrame
            await hover(Point(frame.midX, frame.midY))
            let tooltip = try container.uiNode(matching: .accessibilityIdentifier(id + ".Tooltip")).absoluteFrame
            #expect(tooltip.minY >= frame.maxY)
            #expect(tooltip.width > 0 && tooltip.minX >= 0 && tooltip.maxX <= size.width)
        }
        #expect((try? container.uiNode(matching: .accessibilityIdentifier("Meshes.Tooltip"))) == nil)
        await hover(Point(1, 150))
        #expect((try? container.uiNode(matching: .accessibilityIdentifier("Terrain.Tooltip"))) == nil)
    }

    @MainActor
    @Observable
    final class ToolbarAction {
        var title = "Terrain"
    }

    @Test("A toolbar action can change its help without pointer movement")
    func viewportHelpChanges() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "ViewportAction")))
        }
        let action = ToolbarAction()
        let container = UIContainerView(rootView: EditorViewportToolbar(height: 32) { _ in
            EditorSceneToolbarButton(title: action.title, symbol: "\u{E564}", identifier: "Mode") {}
        }.theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 360, height: 130)
        container.bounds.size = container.frame.size
        func settle() async {
            for _ in 0..<6 {
                await Task.yield()
                container.layoutIfNeeded()
                container.update(1 / 60)
            }
        }
        await settle()
        let button = try container.uiNode(matching: .accessibilityIdentifier("Mode")).absoluteFrame
        let point = Point(button.midX, button.midY)
        container.onMouseEvent(MouseEvent(window: RID(), button: .none, mousePosition: point, phase: .changed, modifierKeys: [], time: 1))
        await settle()
        let first = try container.uiNode(matching: .accessibilityIdentifier("Mode.Tooltip")).absoluteFrame
        action.title = "Mesh Instancing"
        await settle()
        let second = try container.uiNode(matching: .accessibilityIdentifier("Mode.Tooltip")).absoluteFrame
        #expect(second.width > first.width)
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
