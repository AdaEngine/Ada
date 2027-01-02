import AdaScriptCompilerCore
import AdaUI
import Foundation

/// A preview can only evaluate bounded, detached expressions. No runtime host is installed.
@MainActor
final class AdaScriptPreviewActions {
    private typealias Operation = @MainActor (inout [UIValue]) throws -> Void
    private let prefix: String
    private let names: [String]
    private let bindings: [(String, Int)]
    private var fields: [UIValue]
    private var actions: [String: ([String], [Operation])] = [:]
    private weak var context: UIBindingContext?

    init(
        snapshot: AdaScriptPreviewSnapshot,
        session: NativeViewSession,
        sources: [AdaScriptSource],
        script: String,
        context: UIBindingContext
    ) throws {
        self.context = context
        let mapped = snapshot.source.scriptBindings.filter { $0.value.script == script }
        guard Set(mapped.values.map(\.field)).count == mapped.count else {
            throw UIDiagnostic("Multiple preview bindings target the same model field. Use Play.")
        }
        var values = snapshot.models[script] ?? [:]
        let prefix = "@preview:\(script):"
        self.prefix = prefix
        for name in values.keys {
            if let value = context.value(prefix + name) { values[name] = value }
        }
        for (input, binding) in mapped {
            values[binding.field] = context.value(input) ?? snapshot.values[input]
        }
        let names = values.keys.sorted()
        self.names = names
        fields = names.map { values[$0] ?? .null }
        bindings = try mapped.map { input, binding in
            guard let index = names.firstIndex(of: binding.field) else {
                throw UIDiagnostic("Missing preview field '\(binding.field)'")
            }
            return (input, index)
        }
        for (name, action) in snapshot.source.scriptActions where action.script == script {
            let program = try AdaScriptViewProgram.previewAction(sources, script: script, method: action.method, environment: session.environment)
            var symbols = NativeViewSession.Symbols()
            symbols.values = names + program.parameters
            let operations = try Self.lower(program.instructions, fields: names, session: session, symbols: symbols)
            actions[name] = (program.parameters, operations)
        }
    }

    func install() {
        for (name, action) in actions {
            context?.on(name) { [self] arguments in
                guard arguments.count == action.0.count else {
                    throw UIDiagnostic("Invalid preview arguments for '\(name)'")
                }
                var next = fields
                for (input, index) in bindings {
                    if let current = context?.value(input) { next[index] = current }
                }
                for label in action.0 {
                    guard let value = arguments[label] else {
                        throw UIDiagnostic("Missing preview argument '\(label)'")
                    }
                    next.append(value)
                }
                for operation in action.1 { try operation(&next) }
                fields = Array(next.prefix(names.count))
                for (index, field) in names.enumerated() {
                    context?.set(prefix + field, to: fields[index])
                }
                for (input, index) in bindings {
                    context?.set(input, to: fields[index])
                }
            }
        }
    }

    private static func lower(
        _ instructions: [AdaScriptViewProgram.Instruction],
        fields: [String],
        session: NativeViewSession,
        symbols: NativeViewSession.Symbols
    ) throws -> [Operation] {
        try instructions.map { instruction -> Operation in
            switch instruction {
            case let .assignment(target, expression):
                guard target.count == 1, let index = fields.firstIndex(of: target[0].text) else {
                    throw UIDiagnostic("Preview writes require a saved model field. Use Play for the full scene.")
                }
                let evaluate = try session.evaluator(expression, symbols: symbols)
                return { values in values[index] = try evaluate(values) }
            case let .branch(condition, first, second):
                let check = try session.evaluator(condition, symbols: symbols)
                let yes = try lower(first, fields: fields, session: session, symbols: symbols)
                let no = try lower(second, fields: fields, session: session, symbols: symbols)
                return { values in
                    guard case let .bool(flag) = try check(values) else {
                        throw UIDiagnostic("Expected a boolean condition in the preview action.")
                    }
                    for step in flag ? yes : no { try step(&values) }
                }
            default:
                throw UIDiagnostic("This action requires gameplay services. Use Play.")
            }
        }
    }
}
