import AdaScriptCompilerCore
import AdaUI
import Foundation

/// A read-only projection of an entity's saved UI and script values. Preview never creates gameplay instances.
public struct AdaScriptPreviewSnapshot: Sendable {
    public let source: UIComponentSource
    public let values: [String: UIValue]
    let models: [String: [String: UIValue]]

    public init(source: UIComponentSource, scriptables: UIValue = .null) throws {
        self.source = source
        var values = source.inputs
        let instances = scriptables.value(at: ["scripts"])?.array ?? []
        for (input, binding) in source.scriptBindings {
            let matches = instances.filter { $0.value(at: ["type"])?.string == binding.script }
            guard matches.count == 1, let value = matches.first?.value(at: ["payload", binding.field]) else {
                if values[input] != nil { continue }
                throw UIDiagnostic("Missing or ambiguous preview value for \(binding.script).\(binding.field)")
            }
            values[input] = value
        }
        var models: [String: [String: UIValue]] = [:]
        for instance in instances {
            guard let script = instance.value(at: ["type"])?.string,
                case let .object(payload) = instance.value(at: ["payload"]),
                source.scriptActions.values.contains(where: { $0.script == script }) else { continue }
            guard models[script] == nil else {
                throw UIDiagnostic("Ambiguous preview script '\(script)'")
            }
            models[script] = payload
        }
        self.models = models
        self.values = values
    }

    /// Studio stores inspector mappings as JSON text. A native scene can store the same fields as objects.
    public static func decodeSource(_ payload: UIValue) throws -> UIComponentSource {
        guard case var .object(fields) = payload.value(at: ["source"]) ?? payload else {
            throw UIDiagnostic("Expected UI source fields")
        }
        for key in ["inputs", "scriptBindings", "scriptActions"] {
            if let text = fields[key]?.string {
                fields[key] = try JSONDecoder().decode(UIValue.self, from: Data((text.isEmpty ? "{}" : text).utf8))
            }
        }
        return try JSONDecoder().decode(UIComponentSource.self, from: JSONEncoder().encode(UIValue.object(fields)))
    }

    /// Build a replacement model without mutating the last working frame.
    @MainActor
    public func restoredContext(
        from previous: Self, context: UIBindingContext, sources: [AdaScriptSource], previousSources: [AdaScriptSource]
    ) throws -> UIBindingContext? {
        guard previous.source.identifier == source.identifier, previous.source.scriptBindings == source.scriptBindings,
            previous.models.mapValues({ $0.mapValues(\.type) }) == models.mapValues({ $0.mapValues(\.type) }) else { return nil }
        var restored = values
        for (name, initial) in values {
            guard let value = context.value(name), value.type == initial.type else { return nil }
            restored[name] = value
        }
        for (script, payload) in models {
            for (field, initial) in payload {
                let key = "@preview:\(script):\(field)"
                if let value = context.value(key), value.type == initial.type { restored[key] = value }
            }
        }
        // Child state belongs to positional AdaUI slots. Check their layout before reusing the mounted tree.
        struct Slot: Equatable {
            let index: Int
            let name: String
            let type: AdaScriptType?
            let unresolvedInitializer: [String]?
        }
        func slots(_ buffers: [AdaScriptSource]) throws -> [String: [Slot]] {
            var result: [String: [Slot]] = [:]
            for program in try AdaScriptViewProgram.parse(buffers) {
                for (index, field) in program.inputs.enumerated() where field.annotations.contains(where: { $0.name == "State" }) {
                    let type = field.declaredType ?? program.initializers[field.name].flatMap(AdaScriptViewProgram.literalType)
                    let tokens = type == nil ? program.initializers[field.name]?.map(\.text) : nil
                    result[program.schema.id, default: []].append(
                        Slot(index: index, name: field.name, type: type, unresolvedInitializer: tokens)
                    )
                }
            }
            return result
        }
        let updated = try slots(sources)
        guard try slots(previousSources) == updated else { return nil }
        let id = try AdaScriptUISource.identifier(in: sources, requested: source.identifier)
        for field in updated[id] ?? [] {
            guard let value = context.value(field.name) else { return nil }
            restored[field.name] = value
        }
        return UIBindingContext(values: restored)
    }

    /// Static mode never runs model code. Supply a fresh detached context to enable bounded actions.
    @MainActor
    public func makeView(project: URL, sources buffers: [AdaScriptSource]? = nil, interactive: UIBindingContext? = nil) throws -> AnyView {
        let runtime = UIComponentRuntime(resourceRoot: project.appendingPathComponent("Assets", isDirectory: true))
        runtime.enableAdaScript(sourceRoot: project)
        let context = interactive ?? UIBindingContext(values: values)
        for action in source.scriptActions.keys where interactive == nil {
            context.on(action) { _ in }
        }
        guard source.kind == .script else {
            return try runtime.makeView(source: source, context: context)
        }
        let sources: [AdaScriptSource]
        if let buffers {
            let settings = try AdaScriptProjectSettings.load(at: project)
            let root = project.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            let included = buffers.filter { buffer in
                let path = buffer.path.hasPrefix(root) ? String(buffer.path.dropFirst(root.count)) : buffer.path
                return settings?.build.includes(path) != false
            }
            sources = try AdaScriptConditionalCompilation(sources: included, context: settings?.context() ?? .init()).sources
        } else {
            sources = try AdaScriptUISource.projectSources(path: source.path, project: project)
        }
        let identifier = try AdaScriptUISource.identifier(in: sources, requested: source.identifier)
        let registry = try NativeViewRegistry(catalog: runtime.catalog, resources: runtime.resources)
        let session = try NativeViewSession(sources: sources, registry: registry, context: context)
        guard let program = session.scripts[identifier], program.schema.isPreviewable else {
            throw UIDiagnostic("Expected a root view without required builders")
        }
        for field in program.inputs where context.value(field.name) == nil && program.initializers[field.name] == nil {
            let sample: UIValue
            switch field.declaredType {
            case .int, .float: sample = .number(0)
            case .string: sample = .string(field.name)
            case .bool: sample = .bool(false)
            case .list: sample = .array([])
            default: throw UIDiagnostic("Provide a preview value for '\(field.name)'")
            }
            context.set(field.name, to: sample)
        }
        if interactive != nil {
            let models = try Set(source.scriptActions.values.map(\.script)).map { script in
                try AdaScriptPreviewActions(
                    snapshot: self,
                    session: session,
                    sources: sources,
                    script: script,
                    context: context
                )
            }
            for model in models { model.install() }
        }
        return try session.observed(identifier, source: source, validateInitialFrame: true)
    }
}
