@testable import AdaScriptCompilerCore
import Testing

@Suite
struct NativeViewDeclarationTests {
    @Test
    func previewPickerIncludesRootViewsAndExcludesRequiredBuilders() throws {
        let source = """
        struct Panel<Content: View>: View {
            @ViewBuilder let content: () -> Content
            var body: some View { content() }
        }
        struct Battle: View {
            let health: Float
            var body: some View { Panel { Text("Battle") } }
        }
        """
        let views = try AdaScriptSchemaParser.parseViews(sources: [.init(path: "Battle.ada", source: source)])
        #expect(views.filter(\.isPreviewable).map(\.id) == ["Battle"])
    }

    @Test
    func guardsCachedExpansionAndPreservesActionBody() throws {
        let chain = (0...128).map { index in
            let body = index == 0 ? "Spacer()" : "Cell\(index - 1)()"
            return "struct Cell\(index): View { var body: some View { \(body) } }"
        }.joined(separator: "\n")
        #expect(throws: AdaScriptViewBuilderError.self) {
            try AdaScriptViewProgram.parse([.init(path: "Chain.ada", source: chain)])
        }
        let source = #"struct HUD: View { var body: some View { Button("Restart") { battle.finished = false } } }"#
        let views = try AdaScriptViewProgram.parse([.init(path: "Battle.ada", source: source)])
        #expect(views.count == 1)
    }

    @Test
    func validatesScriptArgumentsAndKeyedLoops() throws {
        func parse(_ body: String) throws {
            let code = """
            struct Title: View {
                let text: String
                var body: some View { Text(text) }
            }
            struct Screen: View { var body: some View { \(body) } }
            """
            _ = try AdaScriptViewProgram.parse([.init(path: "Screen.ada", source: code)])
        }
        try parse(#"Title(text: "HP").padding(4).padding(2)"#)
        try parse(#"ForEach(items, id: \.id) { item in Title(text: item.name) }"#)
        for invalid in [
            #"Title(text: 1)"#, "Title()", "Title(other: value)", "ForEach(items, id: 1) { item in Text(item) }",
            "ForEach(items) {}", "for item in items { Title() }"
        ] {
            #expect(throws: AdaScriptViewBuilderError.self) { try parse(invalid) }
        }
    }

    @Test
    func discoversNestedBuildersAndRejectsBadCalls() throws {
        let header = """
        struct Panel<Head: View, Row: View>: View {
            @ViewBuilder let header: () -> Head
            @ViewBuilder let row: (Item) -> Row
            var body: some View {
                VStack {
                    header()
                    ForEach(items, id: \\.id) { item in row(item) }
                }
            }
        }
        """
        func parse(_ body: String) throws -> [AdaScriptViewSchema] {
            let code = header + "\nstruct HUD: View { var body: some View { " + body + " } }"
            return try AdaScriptSchemaParser.parseViews(sources: [.init(path: "Battle.ada", source: code)])
        }
        let views = try parse(#"Panel { Text("HP") } row: { i in if i.ready { Image(i.icon) } else { Text(i.name) } }"#)
        #expect(views.map(\.className) == ["Panel", "HUD"])
        #expect(views.last?.sourcePath == "Battle.ada")
        for invalid in ["Panel {}", "Panel {} row: {}", "Panel {} row: { a, b in Text(a) }", "HUD()", "VStack(spacing: 1, spacing: 2) {}"] {
            #expect(throws: AdaScriptViewBuilderError.self) { try parse(invalid) }
        }
    }

    @Test
    func rowBuilderPreservesInputAndResultTypes() throws {
        let source = """
        struct Inventory<Item: Identifiable, Row: View>: View {
            let items: [Item]
            @ViewBuilder let row: (Item) -> Row
            var body: some View {
                ForEach(items) { item in row(item) }
            }
        }
        """
        let document = AdaScriptSyntaxParser(source: source, path: "Inventory.ada").parse()
        let inventory = try #require(document.types.first)
        let body = try #require(inventory.viewBodyRange)
        #expect(document.tokens[body].first?.text == "ForEach")
        #expect(document.tokens[body].last?.text == "}")
        let row = try #require(inventory.bindings.last)
        #expect(row.syntax.name == "row")
        #expect(row.syntax.declaredType?.displayName == "(Item) -> Row")
    }

    @Test
    func duplicateBodiesHaveNoUnambiguousBody() throws {
        let source = """
        struct Panel: View {
            var body: some View { Text("First") }
            var body: some View { Text("Second") }
        }
        """
        let document = AdaScriptSyntaxParser(source: source, path: "Panel.ada").parse()
        let panel = try #require(document.types.first)
        #expect(panel.viewBodyRange == nil)
    }

    @Test
    func panelInputsExcludeComputedBodyAndLocalBindings() throws {
        let source = #"""
        struct GamePanel<Content: View>: View {
            let title: String
            @ViewBuilder let content: () -> Content
            var body: some View {
                VStack {
                    Text(title)
                    ForEach(items, id: \.id) { item in
                        var label = item.name;
                        Text(label)
                    }
                    content()
                }
            }
        }
        """#
        let document = AdaScriptSyntaxParser(source: source, path: "Panel.ada").parse()
        let panel = try #require(document.syntax.types.first)
        #expect(panel.bindings.map(\.name) == ["title", "content"])
        #expect(panel.bindings.map(\.isConstant) == [true, true])
        #expect(panel.bindings.last?.annotations.first?.name == "ViewBuilder")
        #expect(panel.bindings.last?.declaredType?.displayName == "() -> Content")
        let body = try #require(document.types.first?.viewBodyRange)
        let expressions = document.tokens[body].map(\.text)
        #expect(expressions.first == "VStack")
        #expect(expressions.contains("ForEach"))
        #expect(Array(expressions.suffix(4)) == ["content", "(", ")", "}"])
    }
}
