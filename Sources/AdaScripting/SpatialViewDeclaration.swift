import AdaScriptCompilerCore
import AdaUI
import Math

extension AdaScriptUISource {
    /// Read the public inputs and Button actions of a native view without executing the module.
    public static func bindings(
        in sources: [AdaScriptSource], identifier: String
    ) throws -> (inputs: [UIParameter], actions: [UIActionSignature]) {
        let views = try AdaScriptViewProgram.parse(sources)
        let id = try self.identifier(in: sources, requested: identifier)
        guard let root = views.first(where: { $0.schema.id == id }) else {
            throw UIDiagnostic("Missing native View '\(id)'")
        }
        let inputs = root.inputs.compactMap { field -> UIParameter? in
            guard !field.annotations.contains(where: { ["State", "component", "res", "resource"].contains($0.name) }) else {
                return nil
            }
            let type: UIValueType = switch field.declaredType {
            case .bool: .bool
            case .float, .int: .number
            case .string: .string
            case .list: .array
            case .map: .object
            default: .any
            }
            return UIParameter(field.name, type: type)
        }
        var actions: [String: UIActionSignature] = [:]
        var visited = Set([id])
        func collect(_ items: [AdaScriptViewProgram.Instruction]) {
            for item in items {
                switch item {
                case let .call(call, modifiers):
                    let name = call.symbol.text
                    if name == "Button" {
                        for instruction in call.blocks.flatMap(\.instructions) {
                            guard case .call(let action, _) = instruction else { continue }
                            let parameters = action.arguments.compactMap(\.label).map { UIParameter($0, type: .any) }
                            actions[action.symbol.text] = UIActionSignature(action.symbol.text, parameters: parameters)
                        }
                    } else {
                        if visited.insert(name).inserted, let child = views.first(where: { $0.schema.className == name }) {
                            collect(child.body)
                        }
                        for block in call.blocks { collect(block.instructions) }
                    }
                    for block in modifiers.flatMap(\.blocks) { collect(block.instructions) }
                case let .branch(_, yes, no):
                    collect(yes)
                    collect(no)
                case let .loop(_, _, body):
                    collect(body)
                case .assignment, .local: break
                }
            }
        }
        collect(root.body)
        return (inputs, actions.values.sorted { $0.name < $1.name })
    }
}

extension NativeViewSession {
    /// Conservatively include every expression in this attachment, including inactive branches
    /// and button arguments. Placement expressions can move a surface without invalidating its pixels.
    private func contentSlots(_ body: [Program.Instruction], names: [String]) -> (local: [Int], world: [String]) {
        var used = Set<String>()
        var visited = Set<String>()
        var worldKeys: [String] = []
        func read(_ expression: Program.Expression) {
            for token in expression {
                used.insert(token.text.hasPrefix("$") ? String(token.text.dropFirst()) : token.text)
            }
        }
        func visit(_ instructions: [Program.Instruction]) {
            for instruction in instructions {
                switch instruction {
                case let .call(root, modifiers):
                    for call in [root] + modifiers {
                        let name = call.symbol.text
                        used.insert(name)
                        if let child = scripts[name], visited.insert(name).inserted {
                            for field in child.inputs where field.annotations.contains(where: { ["component", "resource", "res"].contains($0.name) }) {
                                worldKeys.append(NativeViewWorldSystem.childKey(name, field.name))
                            }
                            visit(child.body)
                        }
                        for argument in call.arguments { read(argument.value) }
                        for block in call.blocks { visit(block.instructions) }
                    }
                case let .branch(condition, yes, no):
                    read(condition)
                    visit(yes)
                    visit(no)
                case let .loop(_, collection, body):
                    read(collection)
                    visit(body)
                case let .assignment(target, value):
                    read(target)
                    read(value)
                case let .local(_, value):
                    read(value)
                }
            }
        }
        visit(body)
        return (names.indices.filter { used.contains(names[$0]) }, worldKeys)
    }

    private struct PanelContent {
        let inputs: [UIValue]
        let snapshot: Snapshot
        let view: AnyView
    }

    /// Link placement expressions once, using the same lexical slots as ordinary AdaScript views.
    func spatialBody(_ program: Program) throws -> (@MainActor () throws -> [Attachment])? {
        guard case let .call(root, modifiers)? = program.body.first, root.symbol.text == "SpatialView" else {
            return nil
        }
        let path = program.schema.sourcePath
        guard program.body.count == 1, modifiers.isEmpty, root.arguments.isEmpty, root.blocks.count == 1,
              let block = root.blocks.first, block.parameters.isEmpty else {
            throw diagnostic(root, path, "Expected a single SpatialView builder")
        }
        let names = program.inputs.map(\.name)
        let symbols = Symbols(values: names)
        let panels = try block.instructions.map { instruction -> @MainActor (Frame, Budget) throws -> Attachment in
            guard case let .call(call, modifiers) = instruction, call.symbol.text == "Attachment",
                  call.arguments.count == 1, let id = call.arguments.first, id.label == "id",
                  call.blocks.count == 1, let content = call.blocks.first, content.parameters.isEmpty else {
                throw diagnostic(root, path, "Expected Attachment(id:) with a view builder")
            }
            let slots = contentSlots(content.instructions, names: names)
            var retained: PanelContent?
            let key = try evaluator(id.value, symbols: symbols)
            let render = try compile(content.instructions, symbols: symbols, path: path)
            let placement = try modifiers.map { try placementModifier($0, symbols: symbols, path: path) }
            return { [self] frame, budget in
                let identifier = try key(frame.values)
                guard identifier.string?.isEmpty == false || identifier.number?.isFinite == true else {
                    throw diagnostic(call, path, "Expected a string or numeric attachment ID")
                }
                let inputs = slots.local.map { frame.values[$0] } + slots.world.map { context.value($0) ?? .null }
                let content: PanelContent
                if let retained, retained.inputs == inputs {
                    retained.snapshot.revalidate()
                    content = retained
                } else {
                    var scoped = frame
                    let snapshot = Snapshot(context)
                    scoped.snapshot = snapshot
                    content = PanelContent(inputs: inputs, snapshot: snapshot, view: try render(scoped, budget))
                    retained = content
                }
                var item = Attachment(id: identifier) { content.view }
                item.scriptIdentity = content.snapshot
                for apply in placement { item = try apply(item, frame.values) }
                guard item.isValid else { throw diagnostic(call, path, "Invalid attachment dimensions or pose") }
                return item
            }
        }
        return { [self] in
            let values = try names.map { name -> UIValue in
                guard let value = context.value(name) else { throw diagnostic(root, path, "Missing input '\(name)'") }
                return value
            }
            var frame = Frame(values: values)
            for (index, field) in program.inputs.enumerated() where field.annotations.contains(where: { ["State", "Binding"].contains($0.name) }) {
                frame.bindings[index] = WritableValue(context.binding(field.name))
            }
            let budget = Budget()
            var seen = Set<AnyHashable>()
            return try panels.map { make in
                let panel = try make(frame, budget)
                guard seen.insert(panel.id).inserted else { throw diagnostic(root, path, "Duplicate attachment ID '\(panel.id)'") }
                return panel
            }
        }
    }

    private typealias Placement = @MainActor (Attachment, [UIValue]) throws -> Attachment

    private func placementModifier(_ call: Program.Call, symbols: Symbols, path: String) throws -> Placement {
        let labels = call.arguments.map(\.label)
        guard call.blocks.isEmpty else { throw diagnostic(call, path, "Unexpected placement builder") }
        let name = call.symbol.text
        func symbol(_ expression: Program.Expression) -> String { expression.map(\.text).joined() }
        if name == "billboard", labels == [nil], let value = call.arguments.first {
            switch symbol(value.value) {
            case ".camera": return { panel, _ in panel.billboard(.camera) }
            case ".none": return { panel, _ in panel.billboard(.none) }
            default: throw diagnostic(call, path, "Expected .camera or .none")
            }
        }
        var axis: Attachment.Axis?
        let arguments: [Program.Argument]
        switch name {
        case "frame" where labels == ["width", "height"], "offset" where labels == ["z"],
             "position" where labels == ["x", "y", "z"], "pointsPerMeter" where labels == [nil]:
            arguments = call.arguments
        case "rotation3DEffect" where labels == [nil, "axis"]:
            switch symbol(call.arguments[1].value) {
            case ".x": axis = .x
            case ".y": axis = .y
            case ".z": axis = .z
            default: throw diagnostic(call, path, "Expected .x, .y or .z")
            }
            arguments = [call.arguments[0]]
        default: throw diagnostic(call, path, "Unknown spatial modifier or invalid labels")
        }
        let expressions = try arguments.map { try evaluator($0.value, symbols: symbols) }
        return { [self] panel, values in
            let numbers = try expressions.map { read -> Float in
                guard let number = try read(values).number, Float(number).isFinite else {
                    throw diagnostic(call, path, "Expected a finite number")
                }
                return Float(number)
            }
            if let axis {
                return panel.rotation3DEffect(.radians(numbers[0]), axis: axis)
            }
            switch name {
            case "frame": return panel.frame(width: numbers[0], height: numbers[1])
            case "offset": return panel.offset(z: numbers[0])
            case "position": return panel.position(x: numbers[0], y: numbers[1], z: numbers[2])
            default: return panel.pointsPerMeter(numbers[0])
            }
        }
    }
}
