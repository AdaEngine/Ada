@testable import AdaApp
@_spi(Scripting) import AdaECS
import AdaInput
@testable import AdaRender
import AdaScene
import AdaScripting
@testable import AdaUI
import Foundation
import Math
import Testing

@MainActor @Suite(.serialized)
struct NativeViewWorldTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test
    func detachedWorldInputsAndExpressions() async throws {
        let source = """
        @component(id: "test.ui.hp")
        struct HitPoints {
            @export var hp = 42;
        }
        @resource(id: "test.ui.round")
        struct Round {
            @export var charge = 10;
        }
        @system(id: "test.ui.gain")
        class Gain {
            @res var round: Round;
            func update(context) { round.charge += 5; }
        }
        struct HUD: View {
            @component let health: HitPoints
            @res let round: Round
            var body: some View {
                let shown = max(0, min(health.hp, 100))
                if !(shown < 1) && (round.charge >= 15 || 1 / 0 > 0) {
                    Text("HP " + String(shown))
                }
            }
        }
        """
        let candidate = Result { try AdaScriptPlugin(source: source, name: "WorldHUD") }
        let plugin = try #require(try? candidate.get(), "World HUD compilation: \(candidate)")
        let world = World(name: "HUD")
        let app = AppWorlds(main: world)
        InputPlugin(actions: []).setup(in: app)
        plugin.setup(in: app)
        let descriptor = UIComponentSource(kind: .script, path: "Sources/Main.ada", identifier: "HUD")
        let component = UIComponent(source: descriptor)
        let entity = world.spawn { component }
        #expect(world.insertDynamicComponent(named: "HitPoints", into: entity.id))
        await world.runScheduler(.update)
        await world.runScheduler(.postUpdate)
        let context = try #require(component.scriptBindingContext)
        #expect(context.value("health.hp") == .number(42))
        #expect(context.value("round.charge") == .number(15))
        let preview = try AdaScriptPreviewSnapshot(source: UIComponentSource(
            kind: .script,
            path: descriptor.path,
            identifier: "HUD",
            inputs: ["health": .object(["hp": .number(42)]), "round": .object(["charge": .number(15)])]
        ))
        let view = try preview.makeView(project: FileManager.default.temporaryDirectory, sources: [.init(path: "Main.ada", source: source)])
        let host = UIContainerView(rootView: view)
        host.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        host.layoutSubviews()
        #expect(texts(host.viewTree.rootNode).contains("HP 42"))
        await world.runScheduler(.update)
        await world.runScheduler(.postUpdate)
        #expect(context.value("round.charge") == .number(20))
    }

    private func texts(_ node: ViewNode) -> [String] {
        let own = (node.content as? Text).map { [$0.plainText] } ?? []
        return own + node.transientEnvironmentChildren.flatMap { texts($0) }
    }
}
