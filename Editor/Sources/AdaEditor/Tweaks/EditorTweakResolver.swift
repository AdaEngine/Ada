import Foundation

/// What one control refers to in the open scene, and the value its targets currently have.
struct EditorTweakBinding: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case ready(String)
        case mixed
        case broken(EditorTweakProblem)
    }

    /// Entity identifiers in scene order.
    var targets: [String] = []
    /// Component type or script identifier as the scene stores it.
    var typeName = ""
    var isScript = false
    var field: EditorComponentField?
    var state: State
}

enum EditorTweakResolver {
    private struct Owner {
        var typeName: String
        var isScript: Bool
        var field: EditorComponentField
        var defaults: EditorComponentPayload
    }

    static func resolve(
        _ control: EditorTweakControl,
        in scene: EditorSceneModel,
        scripts: [EditorScriptableObjectDescriptor] = []
    ) -> EditorTweakBinding {
        do {
            let owner = try owner(of: control, scripts: scripts)
            try checkKind(control, owner: owner)
            let matches = scene.entities.filter { selects($0, with: control.targets) }
                .compactMap { entity in payload(of: entity, owner: owner).map { (entity.id, $0) } }
            guard !matches.isEmpty else {
                throw EditorTweakProblem("No object in the scene matches.")
            }
            guard matches.count <= EditorTweakLimits.targets else {
                throw EditorTweakProblem("A control can target 1 to \(EditorTweakLimits.targets) objects.")
            }
            let values = matches.map { value(of: $0.1, control: control, owner: owner) }
            let first = values[0]
            return EditorTweakBinding(
                targets: matches.map(\.0),
                typeName: owner.typeName,
                isScript: owner.isScript,
                field: owner.field,
                state: values.allSatisfy { isSame($0, first, kind: control.kind) } ? .ready(first) : .mixed
            )
        } catch let problem as EditorTweakProblem {
            return EditorTweakBinding(state: .broken(problem))
        } catch {
            return EditorTweakBinding(state: .broken(EditorTweakProblem("The tweak file could not be read.")))
        }
    }

    private static func owner(of control: EditorTweakControl, scripts: [EditorScriptableObjectDescriptor]) throws -> Owner {
        if let name = control.script {
            guard let script = scripts.first(where: { $0.identifier == name }) ?? scripts.first(where: { $0.name == name }) else {
                throw EditorTweakProblem("Unknown script: \(name)")
            }
            guard let declared = script.fields.first(where: { $0.name == control.field }) else {
                throw EditorTweakProblem("Unknown field: \(control.field)")
            }
            var field = EditorComponentField(key: declared.name, label: declared.name, kind: declared.kind, groupPath: declared.groupPath)
            field.defaultValue = declared.defaultValue
            let defaults = Dictionary(script.fields.map { ($0.name, $0.defaultValue) }) { first, _ in first }
            return Owner(typeName: script.identifier, isScript: true, field: field, defaults: defaults)
        }
        let name = control.component ?? ""
        guard let component = component(named: name) else {
            throw EditorTweakProblem("Unknown component: \(name)")
        }
        guard let field = component.fields.first(where: { $0.key == control.field }) else {
            throw EditorTweakProblem("Unknown field: \(control.field)")
        }
        return Owner(typeName: component.typeName, isScript: false, field: field, defaults: component.makeDefaultPayload())
    }

    /// A component by its stored type name, or by a short name that only one component has.
    static func component(named name: String) -> EditorComponentDescriptor? {
        if let descriptor = EditorComponentRegistry.descriptor(named: name), descriptor.typeName == name {
            return descriptor
        }
        let matches = EditorComponentRegistry.descriptors.filter { $0.typeName == name || $0.typeName.split(separator: ".").last.map(String.init) == name }
        return Set(matches.map(\.typeName)).count == 1 ? matches.first : nil
    }

    private static func checkKind(_ control: EditorTweakControl, owner: Owner) throws {
        let kind = owner.field.kind
        let isSupported: Bool
        switch control.kind {
        case .number: isSupported = kind == .float || kind == .int
        case .toggle: isSupported = kind == .bool
        case .color: isSupported = kind == .color || isRadiance(owner.typeName, owner.field.key)
        case .choice:
            switch kind {
            case .string, .int, .enumeration: isSupported = true
            default: isSupported = false
            }
        }
        guard isSupported, owner.field.isEditable else {
            throw EditorTweakProblem("The field \(control.field) does not support this control.")
        }
        guard control.kind == .choice else {
            return
        }
        for option in control.options ?? [] {
            if case let .enumeration(cases) = kind, !cases.contains(option.value) {
                throw EditorTweakProblem("\(option.value) is not a value of the field \(control.field).")
            }
            if kind == .int, Int(option.value) == nil {
                throw EditorTweakProblem("\(option.value) is not a value of the field \(control.field).")
            }
        }
    }

    /// Local lights store their colour as linear radiance.
    static func isRadiance(_ typeName: String, _ field: String) -> Bool {
        field == "radiance" && [EditorBuiltInComponentType.pointLight3D, EditorBuiltInComponentType.spotLight3D].contains(typeName)
    }

    private static func selects(_ entity: EditorSceneEntity, with targets: EditorTweakControl.Targets) -> Bool {
        if let ids = targets.ids {
            return ids.contains(entity.id)
        }
        if let pattern = targets.name {
            return matches(entity.name, pattern: pattern)
        }
        return targets.all == true
    }

    /// Case-sensitive match where `*` is any run of characters and `?` is one character.
    static func matches(_ name: String, pattern: String) -> Bool {
        let text = Array(name)
        let glob = Array(pattern)
        var textIndex = 0
        var globIndex = 0
        var star: Int?
        var resume = 0
        while textIndex < text.count {
            if globIndex < glob.count, glob[globIndex] == "*" {
                star = globIndex
                resume = textIndex
                globIndex += 1
            } else if globIndex < glob.count, glob[globIndex] == "?" || glob[globIndex] == text[textIndex] {
                textIndex += 1
                globIndex += 1
            } else if let star {
                globIndex = star + 1
                resume += 1
                textIndex = resume
            } else {
                return false
            }
        }
        return glob[globIndex...].allSatisfy { $0 == "*" }
    }

    /// The values the entity has for this owner, or nil when it does not carry the component or script.
    private static func payload(of entity: EditorSceneEntity, owner: Owner) -> EditorComponentPayload? {
        let stored: EditorComponentPayload
        if owner.isScript {
            guard case let .array(scripts)? = entity.components[EditorBuiltInComponentType.scriptableComponents]?["scripts"],
                case let .object(script)? = scripts.first(where: { $0.scriptableObjectIdentifier == owner.typeName })
            else {
                return nil
            }
            if case let .object(values)? = script["payload"] {
                stored = values
            } else {
                stored = [:]
            }
        } else {
            guard let values = entity.components[owner.typeName] else {
                return nil
            }
            stored = values
        }
        return owner.defaults.merging(stored) { _, value in value }
    }

    private static func value(of payload: EditorComponentPayload, control: EditorTweakControl, owner: Owner) -> String {
        let field = owner.field
        let stored = field.storedValue(in: payload) ?? field.defaultValue
        switch control.kind {
        case .number:
            return EditorTweakValue.number(stored?.doubleValue ?? 0)
        case .toggle:
            return String(stored?.boolValue ?? false)
        case .color:
            if isRadiance(owner.typeName, field.key) {
                return EditorTweakValue.color(EditorTweakValue.displayColor(radiance: EditorTweakValue.radiance(stored)))
            }
            return EditorTweakValue.color(stored?.colorComponents ?? [1, 1, 1, 1])
        case .choice:
            return field.displayValue(in: payload)
        }
    }

    private static func isSame(_ lhs: String, _ rhs: String, kind: EditorTweakControl.Kind) -> Bool {
        guard kind == .color else {
            return lhs == rhs
        }
        return zip(EditorTweakValue.components(lhs), EditorTweakValue.components(rhs)).allSatisfy { abs($0 - $1) < 0.002 }
    }
}
