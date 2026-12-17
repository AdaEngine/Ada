@_spi(Scripting) import AdaECS
import AdaScene
import AdaScriptCompilerCore
import AdaUI

/// Resolves declared read access before installing the system. UI callbacks receive detached values only.
struct NativeViewWorldSystem: System {
    private struct Access: SystemParameter {
        var access = SystemAccessSet()
        init() {}
        init(from _: World) {}
        func update(from _: World) {}
        func finish(_: World) {}
    }

    private struct Input: Sendable {
        enum Source: Sendable {
            case component(ComponentId)
            case resource(any Resource.Type)
        }
        let name: String
        let source: Source
        let fields: [ReflectedComponentField]

        func snapshot(world: World, entity: Entity.ID) -> UIValue {
            var values: [String: UIValue] = [:]
            for field in fields {
                let value: ReflectedFieldValue?
                switch source {
                case let .component(id): value = world.readComponentField(component: id, entity: entity, field: field)
                case let .resource(type): value = world.readResourceField(type: type, field: field)
                }
                guard let value else {
                    return .null
                }
                values[field.key] = Self.detach(value)
            }
            return .object(values)
        }

        private static func detach(_ value: ReflectedFieldValue) -> UIValue {
            switch value {
            case .null: .null
            case let .bool(flag): .bool(flag)
            case let .int(number): .number(Double(number))
            case let .double(number): .number(number)
            case let .string(text): .string(text)
            case let .array(items): .array(items.map(detach))
            case let .object(fields): .object(fields.mapValues(detach))
            }
        }
    }

    private var access = Access()
    private let targets = Query<Entity, UIComponent>()
    private var inputs: [String: [Input]] = [:]
    private var singleRoot: String?
    var systemIdentifier = "AdaScripting.UI"
    var queries: SystemQueries { SystemQueries(queries: [targets, access]) }

    init(world _: World) {}

    init?(sources: [AdaScriptSource], plugin: String, world: World) throws {
        let views = try AdaScriptViewProgram.parse(sources)
        let roots = views.filter { $0.schema.isPreviewable }
        singleRoot = roots.count == 1 ? roots.first?.schema.id : nil
        systemIdentifier += "." + plugin
        for view in views {
            for field in view.inputs {
                let annotations = field.annotations.map(\.name)
                let isComponent = annotations.contains("component")
                guard isComponent || annotations.contains("res") || annotations.contains("resource") else { continue }
                guard case let .named(typeName) = field.declaredType else {
                    throw UIDiagnostic("Declare a named ECS type for '\(field.name)'")
                }
                let input: Input
                if isComponent {
                    guard let component = AdaScriptPlugin.resolveComponent(named: typeName, world: world) else {
                        throw UIDiagnostic("Unavailable UI component '\(typeName)'")
                    }
                    access.access.addComponentRead(component.identifier)
                    input = Input(name: field.name, source: .component(component.identifier), fields: component.fields)
                } else if let type = RuntimeTypeRegistry.resourceType(named: typeName),
                    let descriptor = RuntimeResourceReflectionRegistry.descriptor(for: type) {
                    access.access.addResourceRead(ObjectIdentifier(type))
                    input = Input(name: field.name, source: .resource(type), fields: descriptor.fields)
                } else if let layout = world.getResource(RuntimeResourceStore.self)?.layout(named: typeName) {
                    access.access.addResourceRead(RuntimeResourceStore.self)
                    input = Input(name: field.name, source: .resource(RuntimeResourceStore.self), fields: layout.fields)
                } else {
                    throw UIDiagnostic("Unavailable UI resource '\(typeName)'")
                }
                inputs[view.schema.id, default: []].append(input)
            }
        }
        if inputs.isEmpty {
            return nil
        }
        let direct = inputs
        let catalog = Dictionary(uniqueKeysWithValues: views.map { ($0.schema.id, $0) })
        for root in roots {
            var seen: Set<String> = [root.schema.id]
            var pending = root.body
            while let instruction = pending.popLast() {
                switch instruction {
                case let .branch(_, first, second):
                    pending += first
                    pending += second
                case let .loop(_, _, body): pending += body
                case let .call(call, _):
                    for block in call.blocks { pending += block.instructions }
                    guard let child = catalog[call.symbol.text], seen.insert(child.schema.id).inserted else { continue }
                    pending += child.body
                    for field in direct[child.schema.id] ?? [] {
                        let name = Self.childKey(child.schema.id, field.name)
                        inputs[root.schema.id, default: []].append(Input(name: name, source: field.source, fields: field.fields))
                    }
                case .assignment, .local: break
                }
            }
        }
    }

    static func childKey(_ view: String, _ field: String) -> String { "@world:\(view):\(field)" }

    /// Called only in the exclusive world transaction, before the candidate's first scheduler tick.
    @MainActor
    func snapshots(in world: World) -> [ObjectIdentifier: [String: UIValue]] {
        var result: [ObjectIdentifier: [String: UIValue]] = [:]
        for entity in world.getEntities() {
            guard let ui = entity.components[UIComponent.self], let source = ui.source, source.kind == .script,
                let fields = inputs[source.identifier.isEmpty ? singleRoot ?? "" : source.identifier],
                let bindings = ui.scriptBindingContext else { continue }
            for field in fields {
                result[ObjectIdentifier(bindings), default: [:]][field.name] = field.snapshot(world: world, entity: entity.id)
            }
        }
        return result
    }

    func update(context: UpdateContext) async {
        await MainActor.run {
            targets.forEach { entity, ui in
                guard let source = ui.source, source.kind == .script,
                    let fields = inputs[source.identifier.isEmpty ? singleRoot ?? "" : source.identifier],
                    let bindings = ui.scriptBindingContext else { return }
                for field in fields {
                    bindings.set(field.name, to: field.snapshot(world: context.world, entity: entity.id))
                }
            }
        }
    }
}
