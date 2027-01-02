import AdaScriptCompilerCore
import AdaScripting
import AdaUI
import Foundation
import Testing

@MainActor @Suite
struct PreviewActionTests {
    @Test
    func refreshKeepsCompatibleState() throws {
        let source = UIComponentSource(kind: .script, path: "Game.ada", identifier: "HUD")
        let snapshot = try AdaScriptPreviewSnapshot(source: source)
        let model = UIBindingContext(values: ["pressed": .bool(true)])
        let code = """
        struct HUD: View {
            @State var pressed: Bool = false
            var body: some View { Text("Ready") }
        }
        """
        func restore(_ updated: String, previous: String) throws -> UIBindingContext? {
            try snapshot.restoredContext(
                from: snapshot, context: model, sources: [.init(path: source.path, source: updated)],
                previousSources: [.init(path: source.path, source: previous)]
            )
        }
        let next = try restore(code.replacingOccurrences(of: "Ready", with: "Updated"), previous: code)
        #expect(next?.value("pressed") == .bool(true))
        #expect(try restore(code.replacingOccurrences(of: "Bool = false", with: "Float = 0"), previous: code) == nil)
        let inferred = code.replacingOccurrences(of: ": Bool", with: "")
        #expect(try restore(inferred.replacingOccurrences(of: "false", with: "0"), previous: inferred) == nil)
        let expression = inferred.replacingOccurrences(of: "false", with: "!false")
        #expect(try restore(expression, previous: expression) != nil)
        #expect(try restore(expression.replacingOccurrences(of: "!false", with: "-1"), previous: expression) == nil)
    }

    @Test
    func interactiveActionsUseAnIsolatedModel() throws {
        let code = """
        @scriptable(id: "battle.model", version: 1)
        class Model {
            @export var hp = 100;
            @uiAction
            func damage() { hp = max(0, hp - 40); }
        }
        struct HUD: View {
            let health: Float
            var body: some View { Button("Hit") { damage() } }
        }
        """
        let source = UIComponentSource(
            kind: .script,
            path: "Sources/Game.ada",
            identifier: "HUD",
            inputs: ["health": .number(100)],
            scriptBindings: ["health": .init(script: "battle.model", field: "hp")],
            scriptActions: ["damage": .init(script: "battle.model", method: "damage")]
        )
        let snapshot = try AdaScriptPreviewSnapshot(source: source)
        let model = UIBindingContext(values: snapshot.values)
        func mount(_ text: String) throws -> AnyView {
            try snapshot.makeView(
                project: FileManager.default.temporaryDirectory,
                sources: [.init(path: source.path, source: text)],
                interactive: model
            )
        }
        let view = try mount(code)
        withExtendedLifetime(view) {
            model.perform("damage")
            #expect(model.value("health") == .number(60))
            model.perform("damage")
            #expect(model.value("health") == .number(20))
            model.set("health", to: .number(80))
            model.perform("damage")
            #expect(model.value("health") == .number(40))
            #expect(snapshot.values["health"] == .number(100))
        }
        #expect(throws: (any Error).self) {
            try mount(code.replacingOccurrences(of: "hp = max(0, hp - 40)", with: "writeFile()"))
        }
        let protected = code.replacingOccurrences(of: "@uiAction", with: "@available(AdaStudio, 0, *) @uiAction")
        #expect(throws: AdaScriptConditionDiagnostic.self) {
            let unavailable = try mount(protected)
            withExtendedLifetime(unavailable) { model.perform("damage") }
        }
        #expect(model.value("health") == .number(40))
        let choice = code.replacingOccurrences(of: "func damage() { hp = max(0, hp - 40); }", with: """
        func damage() {
        #if NEVER
        hp = 9;
        #else
        if #available(AdaStudio, 0, *) { hp = 1; }
        else if #available(AdaEngine, 0, *) { hp = 2; }
        #endif
        }
        """)
        let guarded = try mount(choice)
        withExtendedLifetime(guarded) {
            model.perform("damage")
            #expect(model.value("health") == .number(2))
        }
    }
}
