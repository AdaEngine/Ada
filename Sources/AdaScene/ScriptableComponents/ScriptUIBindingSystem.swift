@_spi(Internal) import AdaECS
@_spi(Internal) import AdaInput
import AdaUI

/// Publishes detached exported script fields after gameplay updates. AdaUI observes the context on its next refresh.
@PlainSystem(dependencies: [.after(ScriptComponentUpdateSystem.self)])
public struct ScriptUIBindingSystem {
    @Res<DeltaTime> private var time
    @ResMut<Input> private var input
    @Commands private var commands
    @ScriptableObjectAccess private var declaredAccess
    @Query<Entity, UIComponent, ScriptableComponents>
    private var components

    @FilterQuery<Entity, UIComponent, Without<ScriptableComponents>>
    private var unboundComponents

    @Query<Entity, CompanionPanel, ScriptableComponents>
    private var companionPanels

    @FilterQuery<Entity, CompanionPanel, Without<ScriptableComponents>>
    private var unboundCompanionPanels

    public init(world _: World) {}

    @MainActor
    public func update(context: UpdateContext) {
        components.forEach { entity, ui, scripts in synchronize(ui, entity: entity, scripts: scripts, world: context.world) }
        unboundComponents.forEach { entity, ui in synchronize(ui, entity: entity, scripts: nil, world: context.world) }
        companionPanels.forEach { entity, panel, scripts in synchronize(panel.ui, entity: entity, scripts: scripts, world: context.world) }
        unboundCompanionPanels.forEach { entity, panel in synchronize(panel.ui, entity: entity, scripts: nil, world: context.world) }
    }

    @MainActor
    private func synchronize(_ ui: UIComponent, entity: Entity, scripts: ScriptableComponents?, world: World) {
        ui.synchronizeScriptBindings(
            read: { mapping in
                let script = try Self.target(mapping.script, in: scripts)
                guard let value = script.readExportedField(mapping.field) else {
                    throw UIDiagnostic("Field '\(mapping.script).\(mapping.field)' is not exported for UI binding.")
                }
                return UIScriptFieldSnapshot(owner: ObjectIdentifier(script), value: UIValue(exportedField: value))
            },
            write: { mapping, value in
                let script = try Self.target(mapping.script, in: scripts)
                guard script.writeExportedField(mapping.field, value: value.exportedField) else {
                    throw UIDiagnostic("Cannot write UI value to '\(mapping.script).\(mapping.field)'. Check the field type.")
                }
            }
        )
        ui.dispatchScriptActions(
            owner: { mapping in
                let script = try Self.target(mapping.script, in: scripts)
                guard script.attachedEntity === entity, script.uiActionArity(mapping.method) != nil else {
                    throw UIDiagnostic("Method '\(mapping.script).\(mapping.method)' is not exported for UI actions.")
                }
                return UIScriptActionOwner(identity: ObjectIdentifier(script), generation: script.uiActionGeneration)
            },
            invoke: { mapping, arguments in
                let script = try Self.target(mapping.script, in: scripts)
                guard script.attachedEntity === entity else { throw ScriptableObjectUIActionError.unavailable(mapping.method) }
                let context = ScriptableObjectContext(entity: entity, world: world, commands: commands, input: input, deltaTime: time.deltaTime)
                try script.invokeUIAction(mapping.method, arguments: arguments.mapValues(\.exportedField), context: context)
            }
        )
    }

    private static func target(_ identifier: String, in components: ScriptableComponents?) throws -> ScriptableObject {
        var match: ScriptableObject?
        for script in components?.scripts ?? [] {
            let descriptor = ScriptableObjectRegistry.descriptor(for: script)
            if descriptor?.identifier == identifier || descriptor?.aliases.contains(identifier) == true {
                guard match == nil else {
                    throw UIDiagnostic("More than one attached script matches '\(identifier)'.")
                }
                match = script
            }
        }
        guard let script = match else {
            throw UIDiagnostic("Expected one attached script '\(identifier)', found 0.")
        }
        return script
    }
}

extension UIValue {
    init(exportedField value: ReflectedFieldValue) {
        switch value {
        case .null: self = .null
        case let .bool(value): self = .bool(value)
        case let .int(value): self = .number(Double(value))
        case let .double(value): self = .number(value)
        case let .string(value): self = .string(value)
        case let .array(values): self = .array(values.map { UIValue(exportedField: $0) })
        case let .object(values): self = .object(values.mapValues { UIValue(exportedField: $0) })
        }
    }

    var exportedField: ReflectedFieldValue {
        switch self {
        case .null: .null
        case let .bool(value): .bool(value)
        case let .number(value): .double(value)
        case let .string(value): .string(value)
        case let .array(values): .array(values.map(\.exportedField))
        case let .object(values): .object(values.mapValues(\.exportedField))
        }
    }
}
