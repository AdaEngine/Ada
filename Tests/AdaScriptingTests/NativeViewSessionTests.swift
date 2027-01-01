@testable import AdaRender
import AdaScriptCompilerCore
@testable import AdaScripting
@testable import AdaUI
import Foundation
import Math
import Testing

@AdaScriptView
struct BattlePanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack {
            Text(title)
            content()
        }
    }
}

@MainActor @Suite(.serialized)
struct NativeViewSessionTests {
    @Test
    func projectSelectionAndRuntimePredicatesAreIndependent() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: project) }
        for folder in ["Sources", ".ada"] {
            try FileManager.default.createDirectory(at: project.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try """
        {"activeBuildTargetID":"mobile","buildTargets":[{"id":"mobile","run":{"destination":"ipados"},
          "build":{"configuration":"release","adaScriptDefines":["DEMO"],"excludedFiles":["Sources/Skip.ada"]}}]}
        """.write(to: project.appendingPathComponent(".ada/project.json"), atomically: true, encoding: .utf8)
        let text = """
        #if DEMO && RELEASE && os(iOS)
        struct HUD: View {
            var body: some View {
                if (#os(\(AdaScriptPlatform.current.rawValue)) && #available(AdaEngine, 0, *) && !#available(AdaStudio, 0, *)) {
                    Panel()
                } else { Text("Wrong host") }
            }
        }
        #else
        struct DebugHUD: View { var body: some View { Text("Wrong target") } }
        #endif
        """
        let sibling = """
        #if DEMO
        struct Panel: View { var body: some View { Text("Selected") } }
        #endif
        """
        for (name, code) in [("HUD", text), ("Panel", sibling), ("Skip", "#if os(Unknown)")] {
            try code.write(to: project.appendingPathComponent("Sources/\(name).ada"), atomically: true, encoding: .utf8)
        }
        let sources = try AdaScriptUISource.projectSources(path: "Sources/HUD.ada", project: project)
        #expect(sources.count == 2)
        #expect(!sources.contains { $0.source.contains("#if") || $0.source.contains("DebugHUD") })
        #expect(throws: (any Error).self) { try AdaScriptUISource.projectSources(path: "Sources/Skip.ada", project: project) }
        let view = try AdaScriptView(sources: sources, identifier: "HUD")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode).contains("Selected"))
        #expect(!texts(container.viewTree.rootNode).contains("Wrong host"))
    }

    @Test
    func previewRejectsAnInvalidStatefulChild() throws {
        let code = """
        struct Meter: View {
            @State var divisor: Float = 0
            var body: some View {
                Rectangle(color: .green).frame(width: 100 / divisor, height: 12)
            }
        }
        struct Battle: View {
            var body: some View { Meter() }
        }
        """
        let source = UIComponentSource(kind: .script, path: "Sources/Battle.ada", identifier: "Battle")
        let snapshot = try AdaScriptPreviewSnapshot(source: source)
        #expect(throws: UIDiagnostic("Invalid operation '/'")) {
            _ = try snapshot.makeView(project: FileManager.default.temporaryDirectory, sources: [.init(path: source.path, source: code)])
        }
    }

    @Test
    func documentChildReceivesScriptInputAndProjectFont() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let assets = project.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let document = UISceneDocument(
            root: .init(type: "Text", arguments: ["text": .init(binding: "result")]),
            inputs: [.init("result", type: .string)]
        )
        try document.encodedYAML().write(to: assets.appendingPathComponent("Result.ui"), atomically: true, encoding: .utf8)
        let code = """
        struct Battle: View {
            var body: some View {
                UI("Result.ui", result: "Победа")
            }
        }
        """
        let sources = [AdaScriptSource(path: "Battle.ada", source: code)]
        let registry = try NativeViewRegistry(resources: UISceneResources(rootURL: assets))
        let result = Result { try AdaScriptView(sources: sources, identifier: "Battle", registry: registry) }
        let view = try #require(try? result.get(), "Document: \(result)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode).contains("Победа"))
        #expect(UICatalog.standard.modifiers["font"] != nil)
    }

    @Test
    func nestedStateAndForwardedBinding() async throws {
        let source = """
        struct Child: View {
            @Binding var ended: Bool
            @State var pressed: Bool = false
            var body: some View {
                if pressed { Text("Нажато") }
                Button("Конец") {
                    pressed = true
                    ended = true
                }
            }
        }
        struct HUD: View {
            @State var finished: Bool = false
            var body: some View {
                VStack {
                    Child(ended: $finished)
                    if finished { Text("Победа") }
                }
            }
        }
        """
        let result = Result { try AdaScriptView(sources: [.init(path: "HUD.ada", source: source)], identifier: "HUD") }
        let view = try #require(try? result.get(), "Nested state: \(result)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        let control = try #require(button(in: container.viewTree.rootNode))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .began, modifierKeys: [], time: 0))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .ended, modifierKeys: [], time: 0.1))
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(10))
            container.layoutSubviews()
        }
        let labels = texts(container.viewTree.rootNode)
        #expect(labels.contains("Нажато"))
        #expect(labels.contains("Победа"))
    }

    @Test(arguments: [false, true])
    func mixedListWithDecoratedSubviews(reversed: Bool) throws {
        let source = """
        struct Decorate<Content: View>: View {
            @ViewBuilder let content: () -> Content
            var body: some View {
                Group(subviews: content()) { children in
                    ForEach(\(reversed ? "children.reversed()" : "children")) { child in child.padding(2) }
                }
            }
        }
        struct HUD: View {
            let items: [Item]
            var body: some View {
                List {
                    Section("Бой") {
                        Decorate { Text("Здоровье"); Text("Заряд") }
                        ForEach(items, id: \\.id) { item in Text(item.name) }
                        let footer = "Итог"
                        Text(footer)
                    }
                }
            }
        }
        """
        let result = Result {
            try AdaScriptView(
                sources: [.init(path: "HUD.ada", source: source)],
                identifier: "HUD",
                registry: NativeViewRegistry(),
                inputs: ["items": .array([.object(["id": .number(1), "name": .string("Атака")])])]
            )
        }
        let view = try #require(try? result.get(), "Mixed content: \(result)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 480)
        container.layoutSubviews()
        let decorated = reversed ? ["Заряд", "Здоровье"] : ["Здоровье", "Заряд"]
        #expect(texts(container.viewTree.rootNode) == ["Бой"] + decorated + ["Атака", "Итог"])
    }

    @Test
    func swiftContainerHostsScriptChildren() throws {
        let source = """
        struct Overlay: View {
            var body: some View {
                BattlePanel(title: "Бой") { Text("Здоровье") }
            }
        }
        """
        let sources = [AdaScriptSource(path: "Battle.ada", source: source)]
        #expect(throws: (any Error).self) { try AdaScriptView(sources: sources, identifier: "Overlay") }
        let registry = try NativeViewRegistry(exports: [BattlePanelAdaScript.descriptor])
        let view = try AdaScriptView(sources: sources, identifier: "Overlay", registry: registry)
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode) == ["Бой", "Здоровье"])
    }

    @Test
    func localStateDrivesHealthAndResult() async throws {
        let source = """
        struct Overlay: View {
            @State var health: Float = 100
            var body: some View {
                VStack {
                    Rectangle(color: .red).frame(width: health * 2, height: 10)
                    if health > 0 { Button("Урон") { health = health - 100 } }
                    else { Text("Поражение") }
                }
            }
        }
        """
        let sources = [AdaScriptSource(path: "Battle.ada", source: source)]
        let result = Result { try AdaScriptView(sources: sources, identifier: "Overlay") }
        let view = try #require(try? result.get(), "Stateful overlay failed: \(result)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        let control = try #require(button(in: container.viewTree.rootNode))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .began, modifierKeys: [], time: 0))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .ended, modifierKeys: [], time: 0.1))
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(10))
            container.layoutSubviews()
        }
        #expect(texts(container.viewTree.rootNode).contains("Поражение"))
    }

    @Test
    func mixedGameplayAndViewModule() throws {
        let source = """
        struct HUD: View {
            var body: some View { Text("Заряд") }
        }
        func charge() { return 100; }
        """
        let result = Result {
            try AdaScriptPlugin(sources: [.init(path: "Battle.ada", source: source)], name: "Battle")
        }
        #expect((try? result.get()) != nil, "Mixed module failed \(result)")
    }

    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test
    func missingHostCapabilitiesFailBeforeMounting() throws {
        let catalog = try UICatalog(views: [], modifiers: [])
        let registry = try NativeViewRegistry(catalog: catalog)
        for body in ["VStack { Text(\"Battle\") }", "Text(\"Battle\").padding(2)"] {
            let code = "struct Battle: View { var body: some View { \(body) } }"
            _ = try AdaScriptView(sources: [.init(path: "Battle.ada", source: code)], identifier: "Battle")
            #expect(throws: (any Error).self) {
                try AdaScriptView(sources: [.init(path: "Battle.ada", source: code)], identifier: "Battle", registry: registry)
            }
        }
    }

    @Test
    func nativePanelPreservesCallerAndSlotOrder() throws {
        let source = """
        struct Panel<Head: View, Row: View>: View {
            let name: String
            @ViewBuilder let header: () -> Head
            @ViewBuilder let row: (String) -> Row
            var body: some View {
                VStack(spacing: 4) {
                    header()
                    row(name)
                }
            }
        }
        struct HUD: View {
            var body: some View {
                let name = "Победа"
                Panel(name: "Заряд") {
                    Text(name).padding(2).padding(4)
                } row: { value in
                    if true { Text(value) } else { Text("Hidden") }
                }
            }
        }
        """
        let sources = [AdaScriptSource(path: "HUD.ada", source: source)]
        let candidate = Result { try AdaScriptView(sources: sources, identifier: "HUD") }
        let view = try #require(try? candidate.get(), "Could not mount panel: \(candidate)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode) == ["Победа", "Заряд"])
    }

    private func texts(_ node: ViewNode) -> [String] {
        let own = (node.content as? Text).map { [$0.plainText] } ?? []
        return own + node.transientEnvironmentChildren.flatMap { texts($0) }
    }

    @Test
    func rowActionsFollowKeysAndDiscardRetiredCaptures() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = project.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let code = """
        struct Inventory: View {
            let items: [Item]
            var body: some View {
                VStack {
                    ForEach(items, id: \\.id) { item in
                        Button(item.title) { select(id: item.id) }
                    }
                }
            }
        }
        """
        try code.write(to: sources.appendingPathComponent("Inventory.ada"), atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: project.appendingPathComponent("Assets"))
        runtime.enableAdaScript(sourceRoot: project)
        let sword = UIValue.object(["id": .number(1), "title": .string("Sword")])
        let shield = UIValue.object(["id": .number(2), "title": .string("Shield")])
        let context = UIBindingContext(values: ["items": .array([sword, shield])])
        context.declaredActions["select"] = .init("select", parameters: [.init("id", type: .number)])
        var choices: [UIValue] = []
        context.on("select") { arguments in choices.append(arguments["id"] ?? .null) }
        let source = UIComponentSource(kind: .script, path: "Sources/Inventory.ada", identifier: "Inventory")
        let result = Result { try runtime.makeView(source: source, context: context) }
        let root = try #require(try? result.get(), "Could not link row action: \(result)")
        let container = UIContainerView(rootView: root)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        let detached = try #require(button(in: container.viewTree.rootNode))
        let originalParent = detached.parent
        let stale = detached.action
        detached.parent = nil
        stale()
        #expect(choices.isEmpty)
        detached.parent = originalParent
        context.set("items", to: .array([shield, sword]))
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(10))
            container.layoutSubviews()
        }
        stale()
        let current = try #require(button(in: container.viewTree.rootNode)).action
        current()
        #expect(choices == [.number(2)])
        context.set("items", to: .array([]))
        current()
        #expect(choices == [.number(2)])
    }

    @Test
    func sceneSourceUpdatesAndRestarts() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = project.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let code = """
        struct Battle: View {
            let result: String
            let finished: Bool
            var body: some View {
                VStack {
                    Text(result)
                    if finished {
                        Button("Снова") { restart() }
                    }
                }
            }
        }
        """
        try code.write(to: sources.appendingPathComponent("Battle.ada"), atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: project.appendingPathComponent("Assets"))
        runtime.enableAdaScript(sourceRoot: project)
        let context = UIBindingContext(values: ["result": .string("Бой"), "finished": .bool(false)])
        var restarts = 0
        context.on("restart") { _ in restarts += 1 }
        let source = UIComponentSource(kind: .script, path: "Sources/Battle.ada", identifier: "Battle")
        let result = Result { try runtime.makeView(source: source, context: context) }
        let view = try #require(try? result.get(), "Scene UI failed: \(result)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(texts(container.viewTree.rootNode).contains("Бой"))
        #expect(button(in: container.viewTree.rootNode) == nil)
        context.set("result", to: .string("Победа"))
        context.set("finished", to: .bool(true))
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(10))
            container.layoutSubviews()
        }
        #expect(texts(container.viewTree.rootNode).contains("Победа"))
        let control = try #require(button(in: container.viewTree.rootNode))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .began, modifierKeys: [], time: 0))
        control.onMouseEvent(.init(window: .empty, button: .left, mousePosition: .zero, phase: .ended, modifierKeys: [], time: 0.1))
        #expect(restarts == 1)
    }

    private func button(in node: ViewNode) -> ButtonViewNode? {
        if let button = node as? ButtonViewNode {
            return button
        }
        for child in node.transientEnvironmentChildren {
            if let match = button(in: child) {
                return match
            }
        }
        return nil
    }

    @Test
    func liveListSurvivesScrollReorderAndSourceReplacement() async throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = project.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        let url = sources.appendingPathComponent("Inventory.ada")
        let code = """
        struct Inventory: View {
            let items: [Item]
            var body: some View {
                List(items, id: \\.id) { item in
                    Button("A " + item.title) { select(id: item.id) }.frame(height: 40)
                }
            }
        }
        """
        try code.write(to: url, atomically: true, encoding: .utf8)
        let runtime = UIComponentRuntime(resourceRoot: project.appendingPathComponent("Assets"))
        runtime.enableAdaScript(sourceRoot: project)
        let rows: [UIValue] = (0..<10_000).map { .object(["id": .number(Double($0)), "title": .string(String($0))]) }
        let context = UIBindingContext(values: ["items": .array(rows)])
        var selections: [UIValue] = []
        context.on("select") { selections.append($0["id"] ?? .null) }
        let source = UIComponentSource(kind: .script, path: "Sources/Inventory.ada", identifier: "Inventory")
        let root = try runtime.makeView(source: source, context: context)
        let container = UIContainerView(rootView: root)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        func scroll(_ node: ViewNode) -> ScrollViewNode? {
            if let node = node as? ScrollViewNode {
                return node
            }
            for child in node.transientEnvironmentChildren {
                if let found = scroll(child) {
                    return found
                }
            }
            return nil
        }
        func jump(_ id: Int) throws {
            let target = try #require(scroll(container.viewTree.rootNode))
            target.scrollToViewNodeIfFoundIt(UIValue.number(Double(id)), anchor: .top)
            container.layoutSubviews()
        }
        for id in [9012, 14, 7854, 600] {
            try jump(id)
            #expect(texts(container.viewTree.rootNode).contains("A \(id)"))
        }
        let old = try #require(button(in: container.viewTree.rootNode)).action
        try code.replacingOccurrences(of: "A ", with: "B ").write(to: url, atomically: true, encoding: .utf8)
        try runtime.reload(url)
        old()
        #expect(selections.isEmpty)
        context.set("items", to: .array(Array(rows.reversed())))
        for _ in 0..<4 {
            try await Task.sleep(for: .milliseconds(10))
            container.layoutSubviews()
        }
        for id in [9864, 187, 5023] {
            try jump(id)
            let visible = texts(container.viewTree.rootNode)
            #expect(visible.contains("B \(id)"))
            #expect(!visible.contains { $0.hasPrefix("A ") })
        }
        context.set("round", to: .object(["hp": .number(42)]))
        let revision = context.revision
        let requiresScheduler = """
        struct Inventory: View {
            @res var round: ChangedRound
            var body: some View { Text(String(round.hp)) }
        }
        """
        try requiresScheduler.write(to: url, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try runtime.reload(url) }
        #expect(context.revision == revision)
        let invalid = """
        struct Inventory: View {
            let items: [Item]
            @State var denominator: Float = 0
            var body: some View { Spacer().frame(width: 100 / denominator) }
        }
        """
        try invalid.write(to: url, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try runtime.reload(url) }
        #expect(context.revision == revision)
        #expect(context.value("denominator") == nil)
        try code.replacingOccurrences(of: "Button(", with: "Unavailable(").write(to: url, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try runtime.reload(url) }
        #expect(texts(container.viewTree.rootNode).contains("B 5023"))
    }

    @Test(arguments: [false, true])
    func listBuildsOnlyVisibleRows(mixed: Bool) throws {
        let code = """
        struct Inventory: View {
            let items: [Item]
            var body: some View {
                List(items, id: \\.id) { item in
                    ItemRow(item.name)
                }
            }
        }
        """
        let source = mixed ? code.replacingOccurrences(
            of: "List(items,",
            with: "List { Section(\"Инвентарь\") { ForEach(items,"
        ).replacingOccurrences(of: "ItemRow(item.name)", with: "ItemRow(item.name) } }") : code
        var built = 0
        let row = NativeViewFactory("ItemRow", parameters: [.init(nil, .string)]) { values, _ in
            built += 1
            return AnyView(Text(values[0].string ?? "").frame(height: 32))
        }
        let items: [UIValue] = (0..<10_000).map { .object(["id": .number(Double($0)), "name": .string("Item \($0)")]) }
        let candidate = Result {
            try AdaScriptView(
                sources: [.init(path: "Inventory.ada", source: source)],
                identifier: "Inventory",
                registry: NativeViewRegistry(exports: [row]),
                inputs: ["items": .array(items)]
            )
        }
        let view = try #require(try? candidate.get(), "List failed: \(candidate)")
        let container = UIContainerView(rootView: view)
        container.frame = Rect(x: 0, y: 0, width: 400, height: 240)
        container.layoutSubviews()
        #expect(built > 0)
        #expect(built < 50)
        #expect(texts(container.viewTree.rootNode).contains("Item 0"))
    }
}
