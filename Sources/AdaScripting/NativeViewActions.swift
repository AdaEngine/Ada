import AdaRender
import AdaScriptCompilerCore
import AdaUI
import Math

extension NativeViewSession {
    /// Resolve handlers outside input delivery. Only detached arguments reach the host.
    func button(_ call: Program.Call, symbols: Symbols, path: String) throws -> Render {
        guard call.arguments.count == 1, call.arguments[0].label == nil, call.blocks.count == 1,
            call.blocks[0].parameters.isEmpty, !call.blocks[0].instructions.isEmpty else {
            throw diagnostic(call, path, "Expected Button(title) with an action block")
        }
        let title = try evaluator(call.arguments[0].value, symbols: symbols)
        let actions = try call.blocks[0].instructions.map { instruction -> @MainActor (Frame) throws -> (@MainActor () -> Void) in
            switch instruction {
            case let .call(action, modifiers) where modifiers.isEmpty && !action.isReference && action.blocks.isEmpty:
                let labels = action.arguments.compactMap(\.label)
                guard labels.count == action.arguments.count else {
                    throw diagnostic(action, path, "Game action arguments require labels")
                }
                let handler = try context.linkedAction(action.symbol.text, labels: labels)
                let reads = try action.arguments.map { try evaluator($0.value, symbols: symbols) }
                return { frame in try handler(reads.map { try $0(frame.values) }) }
            case let .assignment(target, expression):
                let field = target.map(\.text).joined()
                guard let index = symbols.values.lastIndex(of: field) else { throw diagnostic(call, path, "Unknown binding '\(field)'") }
                let read = try evaluator(expression, symbols: symbols)
                return { [weak context] frame in
                    guard let binding = frame.bindings[index] else { throw UIDiagnostic("Expected writable binding '\(field)'") }
                    return { [weak context] in
                        var values = frame.values
                        for (slot, current) in frame.bindings { values[slot] = current.wrappedValue }
                        do { binding.wrappedValue = try read(values) } catch { context?.report(UIDiagnostic(String(describing: error))) }
                    }
                }
            default:
                throw diagnostic(call, path, "Unsupported button action")
            }
        }
        return { frame, _ in
            guard let text = try title(frame.values).string else { throw UIDiagnostic("Expected button title") }
            let handlers = try actions.map { try $0(frame) }
            let snapshot = frame.snapshot
            return AnyView(MountedButton(text) {
                guard snapshot?.isCurrent != false else {
                    return
                }
                for action in handlers { action() }
            })
        }
    }

    func observed(_ identifier: String, source: UIComponentSource, validateInitialFrame: Bool = false, initialize: Bool = true) throws -> AnyView {
        guard let program = scripts[identifier] else { throw UIDiagnostic("Missing view '\(identifier)'") }
        let names = program.inputs.map(\.name)
        for key in source.scriptBindings.keys where !names.contains(key) {
            throw UIDiagnostic("Unknown script view input '\(key)'")
        }
        let spatial = try spatialBody(program)
        if spatial == nil { try prepare(program) }
        for (key, value) in source.inputs where initialize && context.value(key) == nil { context.set(key, to: value) }
        for field in program.inputs where initialize && context.value(field.name) == nil {
            if let expression = program.initializers[field.name] {
                context.set(field.name, to: try evaluator(expression, symbols: Symbols())([]))
            }
        }
        if let spatial {
            if validateInitialFrame { _ = try spatial() }
            return AnyView(SpatialGroup(make: spatial))
        }
        let view = ObservedNativeView(session: self, identifier: identifier, names: names)
        if validateInitialFrame {
            let root = try view.build()
            // Text layout allocates a font atlas. Source-only tooling can run before a render device exists.
            if unsafe RenderEngine.shared != nil {
                let probe = UIContainerView(rootView: root)
                probe.frame = .init(x: 0, y: 0, width: 1280, height: 720)
                probe.layoutSubviews()
                if let error = context.diagnostics.first { throw error }
            }
        }
        return AnyView(view)
    }
}

private struct ObservedNativeView: View {
    let session: NativeViewSession
    let identifier: String
    let names: [String]

    func build() throws -> AnyView {
        var values: [String: UIValue] = [:]
        for name in names { values[name] = session.context.value(name) }
        return try session.mount(identifier, inputs: values, snapshot: .init(session.context))
    }

    var body: some View {
        render()
    }

    private func render() -> AnyView {
        do { return try build() } catch { return AnyView(Text(String(describing: error))) }
    }
}
