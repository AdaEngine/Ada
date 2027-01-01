import AdaScriptCompilerCore
import AdaUI
import Foundation

/// Links lexical slots and native factories once, before mounting any AdaUI controls.
@MainActor
final class NativeViewSession {
    typealias Program = AdaScriptViewProgram
    typealias Builder = @MainActor ([UIValue], Budget, Subviews?) throws -> AnyView
    typealias Render = @MainActor (Frame, Budget) throws -> AnyView
    typealias Evaluate = @MainActor ([UIValue]) throws -> UIValue

    @MainActor
    final class WritableValue {
        private let binding: Binding<UIValue>
        init(_ binding: Binding<UIValue>) { self.binding = binding }
        var wrappedValue: UIValue {
            get { binding.wrappedValue }
            set { binding.wrappedValue = newValue }
        }
    }

    /// Retiring a binding context or publishing a newer frame invalidates its old input closures.
    @MainActor
    final class Snapshot {
        private weak var context: UIBindingContext?
        private var revision: UInt64
        init(_ context: UIBindingContext) {
            self.context = context
            revision = context.revision
        }
        /// Reuse linked button handlers after verifying that all their lexical inputs are unchanged.
        func revalidate() {
            if let context { revision = context.revision }
        }

        var isCurrent: Bool { context?.revision == revision }
        func report(_ diagnostic: UIDiagnostic) { context?.report(diagnostic) }
    }

    struct Frame {
        var snapshot: Snapshot?
        var values: [UIValue] = []
        var builders: [Builder] = []
        var bindings: [Int: WritableValue] = [:]
        var collector: Subviews?
        var groups: [Int: Subviews] = [:]
        var children: [Int: Subviews] = [:]
    }

    struct Symbols {
        var inList = false
        var groups = Set<Int>()
        var children = Set<Int>()
        var values: [String] = []
        var builders: [String] = []
    }

    @MainActor final class Budget {
        private var remaining = 32_768
        func consume() throws {
            guard remaining > 0 else { throw UIDiagnostic("View expansion limit exceeded") }
            remaining -= 1
        }
    }

    let scripts: [String: Program]
    let context: UIBindingContext
    let environment = AdaScriptEnvironment.running()
    private let registry: NativeViewRegistry
    private var linked: [String: Render] = [:]

    init(sources: [AdaScriptSource], registry: NativeViewRegistry, context: UIBindingContext = .init()) throws {
        self.context = context
        let programs = try Program.parse(sources)
        self.scripts = Dictionary(uniqueKeysWithValues: programs.map { ($0.schema.id, $0) })
        self.registry = registry
        for program in programs where registry.controls[program.schema.id] != nil {
            throw UIDiagnostic("Ambiguous native and script view '\(program.schema.id)'")
        }
    }

    func mount(_ identifier: String, inputs: [String: UIValue] = [:], snapshot: Snapshot? = nil) throws -> AnyView {
        guard let program = scripts[identifier] else {
            throw AdaScriptError.invalidManifest("AdaUI views in AdaScript are temporarily unavailable.")
        }
        var values: [UIValue] = []
        for field in program.inputs {
            if let value = inputs[field.name] {
                values.append(value)
            } else if let expression = program.initializers[field.name] {
                values.append(try evaluator(expression, symbols: Symbols())([]))
            } else {
                throw UIDiagnostic("Missing root input '\(field.name)' in \(identifier)")
            }
        }
        var frame = Frame(snapshot: snapshot, values: values)
        for (index, field) in program.inputs.enumerated() where field.annotations.contains(where: { ["State", "Binding"].contains($0.name) }) {
            frame.bindings[index] = WritableValue(context.binding(field.name))
        }
        return try link(program)(frame, Budget())
    }

    func prepare(_ program: Program) throws {
        _ = try link(program)
    }

    private func link(_ program: Program) throws -> Render {
        if let result = linked[program.schema.id] {
            return result
        }
        var symbols = Symbols()
        for input in program.inputs {
            if case .viewBuilder = input.declaredType {
                symbols.builders.append(input.name)
            } else {
                symbols.values.append(input.name)
            }
        }
        let result = try compile(program.body, symbols: symbols, path: program.schema.sourcePath)
        linked[program.schema.id] = result
        return result
    }

    func compile(_ body: [Program.Instruction], symbols: Symbols, path: String) throws -> Render {
        var scope = symbols
        var elements: [Render] = []
        var locals: [(Int, Evaluate)] = []
        for instruction in body {
            switch instruction {
            case .assignment:
                throw UIDiagnostic("Assignments require an action handler")
            case let .local(name, expression):
                locals.append((elements.count, try evaluator(expression, symbols: scope)))
                scope.values.append(name)
            case let .branch(condition, first, second):
                let test = try evaluator(condition, symbols: scope)
                let yes = try compile(first, symbols: scope, path: path)
                let no = try compile(second, symbols: scope, path: path)
                elements.append { frame, budget in
                    guard let flag = try test(frame.values).bool else { throw UIDiagnostic("Expected boolean condition") }
                    return AnyView(try (flag ? yes : no)(frame, budget).id(flag))
                }
            case let .loop(name, collection, children):
                elements.append(try loop(collection, key: "id", item: name, children: children, symbols: scope, path: path))
            case let .call(call, modifiers):
                let base = try invocation(call, symbols: scope, path: path)
                let styles = try modifiers.map { modifier -> (NativeViewFactory, [Evaluate]) in
                    guard let style = registry.modifiers[modifier.symbol.text], modifier.blocks.isEmpty else {
                        throw diagnostic(modifier, path, "Unknown or unsupported modifier")
                    }
                    return (style, try arguments(modifier, factory: style, symbols: scope, path: path))
                }
                elements.append { frame, budget in
                    try budget.consume()
                    var view = try base(frame, budget)
                    for (style, read) in styles {
                        view = try style.make(read.map { try $0(frame.values) }, view)
                    }
                    return view
                }
            }
        }
        return { frame, budget in
            var frame = frame
            let collector = frame.collector
            frame.collector = nil
            var local = 0
            var rendered: [AnyView] = []
            for (index, element) in elements.enumerated() {
                while local < locals.count, locals[local].0 == index {
                    frame.values.append(try locals[local].1(frame.values))
                    local += 1
                }
                rendered.append(try element(frame, budget))
            }
            let children = rendered
            collector?.views = children
            if children.count == 1 {
                return children[0]
            }
            return AnyView(ForEach(0..<children.count) { children[$0] })
        }
    }

    private func invocation(_ call: Program.Call, symbols: Symbols, path: String) throws -> Render {
        let name = call.symbol.text
        if name == "UI" {
            guard let resources = registry.resources, call.blocks.isEmpty, let first = call.arguments.first,
                first.label == nil || first.label == "path",
                let file = try evaluator(first.value, symbols: Symbols())([]).string, file.hasSuffix(".ui") else {
                throw diagnostic(call, path, "Expected a project .ui document")
            }
            let url = try resources.resolve(file)
            let document = try resources.load(url)
            let arguments = try call.arguments.dropFirst().map { argument -> (String, Evaluate) in
                guard let label = argument.label, document.inputs.contains(where: { $0.name == label }) else {
                    throw diagnostic(call, path, "Unknown document input")
                }
                return (label, try evaluator(argument.value, symbols: symbols))
            }
            let catalog = registry.catalog
            return { [context] frame, _ in
                var inputs: [String: UIValue] = [:]
                for (key, read) in arguments { inputs[key] = try read(frame.values) }
                let child = UIBindingContext(values: inputs, parent: context)
                let instance = try UISceneInstance(document: document, context: child, catalog: catalog, resources: resources, sourceURL: url)
                return AnyView(UISceneView(session: instance))
            }
        }
        if call.isReference, let slot = symbols.values.lastIndex(of: name), symbols.children.contains(slot) {
            return { frame, _ in
                guard let child = frame.children[slot]?.views.first else { throw UIDiagnostic("Missing subview") }
                return child
            }
        }
        if name == "Group", call.arguments.first?.label == "subviews" {
            guard call.arguments.count == 1, call.blocks.count == 1, let block = call.blocks.first,
                block.parameters.count == 1, let parameter = block.parameters.first,
                let builder = call.arguments.first?.value.map(\.text), builder.count == 3, builder[1] == "(", builder[2] == ")",
                let slot = symbols.builders.firstIndex(of: builder[0]) else { throw diagnostic(call, path, "Expected content()") }
            var scope = symbols
            let group = scope.values.count
            scope.groups.insert(group)
            scope.values.append(parameter)
            let render = try compile(block.instructions, symbols: scope, path: path)
            return { frame, budget in
                guard frame.builders.indices.contains(slot) else { throw UIDiagnostic("Missing content") }
                let children = Subviews()
                _ = try frame.builders[slot]([], budget, children)
                var local = frame
                local.values.append(.null)
                local.groups[group] = children
                return try render(local, budget)
            }
        }
        if name == "Section" || (name == "List" && call.arguments.isEmpty) {
            guard call.blocks.count == 1, let block = call.blocks.first, block.parameters.isEmpty,
                call.arguments.count <= 1 else { throw diagnostic(call, path, "Expected list content") }
            let title = try call.arguments.first.map { try evaluator($0.value, symbols: symbols) }
            var scope = symbols
            scope.inList = name == "List" || symbols.inList
            let render = try compile(block.instructions, symbols: scope, path: path)
            return { frame, budget in
                let content = try render(frame, budget)
                if name == "List" {
                    return AnyView(ScrollView { VStack { content } })
                }
                if let title, let label = try title(frame.values).string {
                    return AnyView(VStack { Text(label); content })
                }
                return AnyView(VStack { content })
            }
        }
        if let slot = symbols.builders.firstIndex(of: name) {
            let reads = try call.arguments.map { try evaluator($0.value, symbols: symbols) }
            return { frame, budget in
                guard frame.builders.indices.contains(slot) else { throw UIDiagnostic("Missing builder input") }
                return try frame.builders[slot](reads.map { try $0(frame.values) }, budget, nil)
            }
        }
        if name == "Button" {
            return try button(call, symbols: symbols, path: path)
        }
        if call.isCollection, let row = call.blocks.first, let item = row.parameters.first {
            let tokens = call.arguments[0].value.map(\.text)
            if let first = tokens.first, let group = symbols.values.lastIndex(of: first), symbols.groups.contains(group) {
                let reversed = tokens == [first, ".", "reversed", "(", ")"]
                guard tokens.count == 1 || reversed else { throw diagnostic(call, path, "Invalid subviews") }
                var scope = symbols
                let slot = scope.values.count
                scope.children.insert(slot)
                scope.values.append(item)
                let rowBody = try compile(row.instructions, symbols: scope, path: path)
                return { frame, budget in
                    guard let children = frame.groups[group] else { throw UIDiagnostic("Missing subviews") }
                    let indices = Array(children.views.indices)
                    let views = try indices.map { index in
                        var local = frame
                        local.values.append(.null)
                        local.children[slot] = Subviews([children.views[index]])
                        return try rowBody(local, budget)
                    }
                    return AnyView(ForEach(reversed ? Array(indices.reversed()) : indices, id: \.self) { views[$0] })
                }
            }
            let key = call.arguments.dropFirst().first?.value.last?.text ?? "id"
            return try loop(call.arguments[0].value, key: key, item: item, children: row.instructions, symbols: symbols, path: path, lazy: name == "List")
        }
        if let script = scripts[name] {
            let render = try link(script)
            var reads: [Evaluate] = []
            var state = Set<Int>()
            var forwarded: [Int: Int] = [:]
            for field in script.inputs {
                if case .viewBuilder = field.declaredType { continue }
                if field.annotations.contains(where: { ["component", "resource", "res"].contains($0.name) }) {
                    let key = NativeViewWorldSystem.childKey(name, field.name)
                    reads.append { [context] _ in
                        guard let value = context.value(key) else { throw UIDiagnostic("Missing ECS input '\(field.name)' in \(name)") }
                        return value
                    }
                    continue
                }
                if field.annotations.contains(where: { $0.name == "State" }) { state.insert(reads.count) }
                if let argument = call.arguments.first(where: { $0.label == field.name }) {
                    if field.annotations.contains(where: { $0.name == "Binding" }) {
                        guard argument.value.count == 2, argument.value[0].text == "$",
                              let slot = symbols.values.lastIndex(of: argument.value[1].text) else {
                            throw diagnostic(call, path, "Expected a projected binding")
                        }
                        forwarded[reads.count] = slot
                        reads.append { values in
                            guard values.indices.contains(slot) else { throw UIDiagnostic("Missing binding value") }
                            return values[slot]
                        }
                    } else {
                        reads.append(try evaluator(argument.value, symbols: symbols))
                    }
                } else if let expression = script.initializers[field.name] {
                    reads.append(try evaluator(expression, symbols: Symbols()))
                } else {
                    throw diagnostic(call, path, "Unbound input '\(field.name)'")
                }
            }
            let blocks = try call.blocks.map { block -> Render in
                var child = symbols
                child.values += block.parameters
                return try compile(block.instructions, symbols: child, path: path)
            }
            return { frame, budget in
                let builders: [Builder] = blocks.map { block in
                    { parameters, budget, collector in
                        var captured = frame
                        captured.collector = collector
                        captured.values += parameters
                        return try block(captured, budget)
                    }
                }
                var child = Frame(snapshot: frame.snapshot, values: try reads.map { try $0(frame.values) }, builders: builders)
                for (target, source) in forwarded {
                    guard let binding = frame.bindings[source] else { throw UIDiagnostic("Expected a writable parent binding") }
                    child.bindings[target] = binding
                }
                if !state.isEmpty {
                    return AnyView(StatefulChild(frame: child, slots: state, render: render))
                }
                return try render(child, budget)
            }
        }
        guard let factory = registry.controls[name], call.blocks.count == factory.slots.count else {
            throw diagnostic(call, path, "Unavailable view or incorrect content")
        }
        let reads = try arguments(call, factory: factory, symbols: symbols, path: path)
        var nested = symbols
        nested.inList = false
        let contents = try zip(call.blocks, factory.slots).map { block, slot -> Render in
            guard block.parameters.count == slot.parameters.count, block.label == nil || block.label == slot.label else {
                throw diagnostic(call, path, "Invalid native builder '\(slot.label)'")
            }
            var local = nested
            local.values += block.parameters
            return try compile(block.instructions, symbols: local, path: path)
        }
        if case let .simple(make) = factory.implementation {
            let content = contents.first
            return { frame, budget in
                try make(reads.map { try $0(frame.values) }, content?(frame, budget) ?? AnyView(EmptyView()))
            }
        }
        guard case let .composite(construct) = factory.implementation else {
            throw diagnostic(call, path, "Invalid native factory")
        }
        return { [context] frame, budget in
            let builders: [NativeViewFactory.Content] = contents.map { render in
                { [weak budget] arguments in
                    var child = frame
                    child.values += arguments
                    do {
                        return try render(child, budget ?? Budget())
                    } catch {
                        context.report(UIDiagnostic(String(describing: error)))
                        return AnyView(Text(String(describing: error)))
                    }
                }
            }
            return try construct(reads.map { try $0(frame.values) }, builders)
        }
    }

    private func arguments(_ call: Program.Call, factory: NativeViewFactory, symbols: Symbols, path: String) throws -> [Evaluate] {
        var index = 0
        var reads: [Evaluate] = []
        for parameter in factory.parameters {
            guard index < call.arguments.count, call.arguments[index].label == parameter.label else {
                guard let fallback = parameter.fallback else { throw diagnostic(call, path, "Missing argument") }
                reads.append { _ in fallback }
                continue
            }
            let expression = call.arguments[index].value
            if let actual = Program.literalType(expression), !parameter.type.accepts(actual) {
                throw diagnostic(call, path, "Expected \(parameter.type.displayName), got \(actual.displayName)")
            }
            let read = try evaluator(expression, symbols: symbols)
            reads.append { values in
                let value = try read(values)
                switch (parameter.type, value) {
                case (.string, .string), (.bool, .bool): return value
                case let (.float, .number(number)) where Float(number).isFinite: return value
                default: throw UIDiagnostic("Incompatible native argument")
                }
            }
            index += 1
        }
        guard index == call.arguments.count else { throw diagnostic(call, path, "Unexpected argument") }
        return reads
    }

    private func loop(
        _ expression: Program.Expression, key: String, item: String, children: [Program.Instruction], symbols: Symbols, path: String, lazy: Bool = false
    ) throws -> Render {
        let data = try evaluator(expression, symbols: symbols)
        var child = symbols
        child.inList = false
        child.values.append(item)
        let render = try compile(children, symbols: child, path: path)
        return { frame, budget in
            guard let items = try data(frame.values).array else { throw UIDiagnostic("Expected array") }
            var seen = Set<UIValue>()
            var rows: [Row] = []
            for value in items {
                try budget.consume()
                let id: UIValue
                if key == "self" { id = value } else if case let .object(fields) = value, let field = fields[key] { id = field } else { throw UIDiagnostic("Missing item ID") }
                guard id != .null, seen.insert(id).inserted else { throw UIDiagnostic("Invalid or duplicate item ID") }
                rows.append(Row(id: id, value: value))
            }
            if lazy || symbols.inList {
                let stack = LazyVStack(rows, estimatedRowHeight: 40) { row in
                    DetachedRow(frame: frame, value: row.value, render: render)
                }
                return lazy ? AnyView(ScrollView { stack }) : AnyView(stack)
            }
            let views = try rows.map { row in
                var local = frame
                local.values.append(row.value)
                return try render(local, budget)
            }
            return AnyView(ForEach(Array(rows.enumerated()), id: \.element.id) { views[$0.offset] })
        }
    }

    struct Row: Identifiable {
        let id: UIValue
        let value: UIValue
    }

    func diagnostic(_ call: Program.Call, _ path: String, _ detail: String) -> AdaScriptViewBuilderError {
        .init(path: path, line: call.symbol.range.start.line + 1, message: "\(detail) for '\(call.symbol.text)'")
    }
}
