@testable import AdaRender
import AdaScripting
@testable import AdaUI
import Foundation
import Math
import Testing

@AdaScriptView
struct NativeDialog<Header: View, Row: View, Footer: View>: View {
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (String, Float) -> Row
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack {
            header()
            row("Health", 10)
            footer()
        }
    }
}

@MainActor @Suite
struct NativeDialogTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test
    func swiftInvokesThreeScriptBuilders() throws {
        let source = """
        struct Battle: View {
            let result: String
            var body: some View {
                NativeDialog {
                    Text("Start")
                } row: { name, amount in
                    if amount > 0 { Text(name) }
                } footer: {
                    Text(result)
                }
            }
        }
        """
        let registry = try NativeViewRegistry(exports: [NativeDialogAdaScript.descriptor])
        func mount(_ code: String) throws -> AdaScriptView {
            try AdaScriptView(
                sources: [.init(path: "Battle.ada", source: code)],
                identifier: "Battle",
                registry: registry,
                inputs: ["result": .string("End")]
            )
        }
        let container = UIContainerView(rootView: try mount(source))
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode) == ["Start", "Health", "End"])
        #expect(throws: (any Error).self) { try mount(source.replacingOccurrences(of: "footer:", with: "bar:")) }
        #expect(throws: (any Error).self) { try mount(source.replacingOccurrences(of: "name, amount in", with: "name in")) }
    }

    @Test
    func titleUpdatesPreserveFocusedContentAndLinkedAction() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let code = """
        struct GamePanel<Content: View>: View {
            let title: String
            @ViewBuilder let content: () -> Content
            var body: some View {
                VStack(spacing: 8) {
                    Text(title)
                    Divider()
                    content()
                }
            }
        }
        struct Battle: View {
            let title: String
            var body: some View {
                GamePanel(title: title) { Button("OK") { confirm() }.padding(2) }
            }
        }
        """
        try code.write(to: project.appendingPathComponent("Sources/Battle.ada"), atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: project)
        runtime.enableAdaScript(sourceRoot: project)
        let context = UIBindingContext(values: ["title": .string("First")])
        var confirmations = 0
        context.on("confirm") { _ in confirmations += 1 }
        let source = UIComponentSource(kind: .script, path: "Sources/Battle.ada", identifier: "Battle")
        let container = UIContainerView(rootView: try runtime.makeView(source: source, context: context))
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        container.focusManager.focusNext()
        let button = try #require(container.focusManager.focusedNode as? ButtonViewNode)
        context.on("confirm") { _ in Issue.record("Unexpected action relink") }
        for title in ["Second", "Third"] {
            context.set("title", to: .string(title))
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(10))
                container.layoutSubviews()
            }
            #expect(texts(container.viewTree.rootNode).contains(title))
            #expect(container.focusManager.focusedNode === button)
        }
        button.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .began, modifierKeys: [], time: 0))
        button.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .ended, modifierKeys: [], time: 0.1))
        #expect(confirmations == 1)
    }

    @Test
    func fileWatcherCannotRemoveWorldAccess() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let file = project.appendingPathComponent("Sources/Battle.ada")
        let code = """
        struct Battle: View {
            @res var round: Round
            var body: some View { Text(String(round.hp)) }
        }
        """
        try code.write(to: file, atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: project)
        runtime.enableAdaScript(sourceRoot: project)
        let context = UIBindingContext(values: ["round": .object(["hp": .number(42)])])
        let source = UIComponentSource(kind: .script, path: "Sources/Battle.ada", identifier: "Battle")
        let mounted = try runtime.makeView(source: source, context: context)
        try code.replacingOccurrences(of: "@res", with: "@State").write(to: file, atomically: true, encoding: .utf8)
        withExtendedLifetime(mounted) {
            #expect(throws: (any Error).self) { try runtime.reload(file) }
        }
    }

    private func texts(_ node: ViewNode) -> [String] {
        let own = (node.content as? Text).map { [$0.plainText] } ?? []
        return own + node.transientEnvironmentChildren.flatMap { texts($0) }
    }
}
