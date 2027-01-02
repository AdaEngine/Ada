@_exported import AdaUIDescription
import Foundation
import Observation

/// Instance-owned UI data and actions. Bind existing game state explicitly with `bind`.
@MainActor @Observable
public final class UIBindingContext {
    public typealias Action = @MainActor ([String: UIValue]) throws -> Void
    private var values: [String: UIValue]
    /// The active script generation has scheduler-owned reads. Only its world may replace it.
    @ObservationIgnored package var requiresWorldReload = false
    @ObservationIgnored private var bindings: [String: Binding<UIValue>] = [:]
    @ObservationIgnored private var handlers: [String: Action] = [:]
    @ObservationIgnored var declaredActions: [String: UIActionSignature] = [:]
    public private(set) var diagnostics: [UIDiagnostic] = []
    // Script slots expose their own observed values. A change within the same scalar type
    // increments the public revision without invalidating unrelated bindings.
    @ObservationIgnored var scriptSlots: [String: UIScriptBindingData.Slot] = [:]
    private var invalidations: UInt64 = 0
    private var scalarUpdates: UInt64 = 0
    public var revision: UInt64 { invalidations &+ scalarUpdates }

    func scriptValueChanged() { scalarUpdates &+= 1 }

    func scriptNumber(_ path: String) -> UIScriptBindingData.Slot? {
        _ = invalidations
        return scriptSlots[path]
    }

    func scriptText(_ path: String) -> UIScriptBindingData.Slot? {
        _ = invalidations
        guard let slot = scriptSlots[path], slot.hasString else {
            return nil
        }
        return slot
    }

    @ObservationIgnored private let parent: UIBindingContext?
    public init(values: [String: UIValue] = [:], parent: UIBindingContext? = nil) {
        self.values = values
        self.parent = parent
    }

    public func value(_ path: String) -> UIValue? {
        _ = invalidations
        if let binding = bindings[path] {
            return binding.wrappedValue
        }
        if let value = values[path] {
            return value
        }
        let parts = path.split(separator: ".").map(String.init)
        guard let first = parts.first else {
            return nil
        }
        return (bindings[first]?.wrappedValue ?? values[first])?.value(at: parts.dropFirst()) ?? parent?.value(path)
    }

    public func set(_ path: String, to value: UIValue) {
        guard self.value(path) != value else {
            return
        }
        if let binding = bindings[path] {
            binding.wrappedValue = value
        } else if values[path] != nil {
            values[path] = value
        } else {
            let parts = path.split(separator: ".").map(String.init)
            if let first = parts.first, parts.count > 1,
                let original = bindings[first]?.wrappedValue ?? values[first],
                let updated = original.setting(value, at: parts.dropFirst()) {
                if let binding = bindings[first] {
                    binding.wrappedValue = updated
                } else {
                    values[first] = updated
                }
            } else if let parent, parent.value(path) != nil {
                parent.set(path, to: value)
            } else {
                values[path] = value
            }
        }
        invalidations &+= 1
    }

    public func bind(_ name: String, to binding: Binding<UIValue>) {
        let existed = bindings[name] != nil && scriptSlots.removeValue(forKey: name) == nil
        bindings[name] = binding
        if !existed {
            invalidations &+= 1
        }
    }

    public func unbind(_ name: String) {
        bindings.removeValue(forKey: name)
        if scriptSlots.removeValue(forKey: name) != nil { invalidate() }
    }

    public func binding(_ name: String) -> Binding<UIValue> {
        Binding(get: { self.value(name) ?? .null }, set: { self.set(name, to: $0) })
    }

    public func on(_ name: String, perform action: @escaping Action) { handlers[name] = action }
    public func hasAction(_ name: String) -> Bool { handlers[name] != nil || parent?.hasAction(name) == true }

    /// Resolve the handler and parameter order once. Events carry only detached values.
    package func linkedAction(_ name: String, labels: [String]) throws -> @MainActor ([UIValue]) throws -> (@MainActor () -> Void) {
        guard let action = handlers[name] else {
            if let parent {
                return try parent.linkedAction(name, labels: labels)
            }
            throw UIDiagnostic("Missing action '\(name)'.")
        }
        let parameters = actionSignature(name)?.parameters
        guard Set(labels).count == labels.count, parameters == nil || parameters?.map(\.name) == labels else {
            throw UIDiagnostic("Unexpected argument labels for action '\(name)'.")
        }
        return { [weak self] values in
            guard labels.count == values.count else { throw UIDiagnostic("Invalid argument count for '\(name)'.") }
            if let parameters {
                for (parameter, value) in zip(parameters, values) where !parameter.type.accepts(value) {
                    throw UIDiagnostic("Invalid '\(parameter.name)' argument for action '\(name)'.")
                }
            }
            let arguments = Dictionary(uniqueKeysWithValues: zip(labels, values))
            return { [weak self] in
                guard let self else {
                    return
                }
                do {
                    try action(arguments)
                    invalidations &+= 1
                } catch {
                    report(UIDiagnostic(error.localizedDescription))
                }
            }
        }
    }

    func actionSignature(_ name: String) -> UIActionSignature? {
        declaredActions[name] ?? parent?.actionSignature(name)
    }
    public func invalidate() { invalidations &+= 1 }

    public func perform(_ name: String, arguments: [String: UIValue] = [:]) {
        do {
            guard let action = handlers[name] else {
                if let parent {
                    parent.perform(name, arguments: arguments)
                    return
                }
                throw UIDiagnostic("Missing action '\(name)'.")
            }
            if let signature = actionSignature(name) {
                for parameter in signature.parameters {
                    guard let value = arguments[parameter.name], parameter.type.accepts(value) else {
                        throw UIDiagnostic("Invalid '\(parameter.name)' argument for action '\(name)'.")
                    }
                }
            }
            try action(arguments)
            invalidations &+= 1
        } catch {
            report(UIDiagnostic(error.localizedDescription))
        }
    }

    public func report(_ diagnostic: UIDiagnostic) {
        if diagnostics.last != diagnostic {
            diagnostics.append(diagnostic)
        }
    }

    struct Snapshot {
        let values: [String: UIValue]
        let bindings: [String: Binding<UIValue>]
        let scriptSlots: [String: UIScriptBindingData.Slot]
        let handlers: [String: Action]
        let declaredActions: [String: UIActionSignature]
    }

    func snapshot() -> Snapshot { Snapshot(values: values, bindings: bindings, scriptSlots: scriptSlots, handlers: handlers, declaredActions: declaredActions) }
    func restore(_ snapshot: Snapshot) {
        values = snapshot.values
        bindings = snapshot.bindings
        scriptSlots = snapshot.scriptSlots
        handlers = snapshot.handlers
        declaredActions = snapshot.declaredActions
        invalidations &+= 1
    }

    public func applyDefaults(_ inputs: [UIParameter]) {
        for input in inputs where value(input.name) == nil {
            if let value = input.defaultValue {
                set(input.name, to: value)
            }
        }
    }
}
