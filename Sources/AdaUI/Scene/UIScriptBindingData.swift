import Foundation
import Logging
import Observation

package struct UIScriptFieldSnapshot {
    package let owner: ObjectIdentifier
    package let value: UIValue

    package init(owner: ObjectIdentifier, value: UIValue) {
        self.owner = owner
        self.value = value
    }
}

package struct UIScriptActionOwner: Equatable {
    package let identity: ObjectIdentifier
    package let generation: UInt64

    package init(identity: ObjectIdentifier, generation: UInt64) {
        self.identity = identity
        self.generation = generation
    }
}

/// Detached UI values. UI callbacks enqueue writes; only the script synchronization system applies them.
@MainActor
final class UIScriptBindingData {
    let context: UIBindingContext
    private var slots: [String: Slot] = [:]
    private var actions: [QueuedAction] = []
    private var actionOwners: [String: UIScriptActionOwner] = [:]
    private var actionErrors: [String: String] = [:]

    private struct QueuedAction {
        let name: String
        let owner: UIScriptActionOwner
        let arguments: [String: UIValue]
    }

    init(values: [String: UIValue], actions: [String: UIScriptActionBinding]) {
        context = UIBindingContext(values: values)
        for name in actions.keys {
            context.on(name) { [weak self] arguments in
                guard let self, let owner = self.actionOwners[name] else {
                    return
                }
                self.actions.append(QueuedAction(name: name, owner: owner, arguments: arguments))
            }
        }
    }

    func dispatch(
        mappings: [String: UIScriptActionBinding],
        owner: (UIScriptActionBinding) throws -> UIScriptActionOwner,
        invoke: (UIScriptActionBinding, [String: UIValue]) throws -> Void
    ) {
        for (name, mapping) in mappings {
            do {
                let activeOwner = try owner(mapping)
                if actionOwners.updateValue(activeOwner, forKey: name) != activeOwner {
                    actionErrors[name] = nil
                }
            } catch {
                actionOwners[name] = nil
                reportAction(name, error: error)
            }
        }
        let pending = actions
        actions.removeAll(keepingCapacity: true)
        for action in pending {
            guard let mapping = mappings[action.name], actionOwners[action.name] == action.owner else { continue }
            do {
                try invoke(mapping, action.arguments)
                actionErrors[action.name] = nil
            } catch {
                reportAction(action.name, error: error)
            }
        }
    }

    private func reportAction(_ name: String, error: any Error) {
        let message = "UI action '\(name)': \(error.localizedDescription)"
        guard actionErrors[name] != message else {
            return
        }
        actionErrors[name] = message
        context.report(UIDiagnostic(message))
    }

    func synchronize(
        mappings: [String: UIScriptFieldBinding],
        read: (UIScriptFieldBinding) throws -> UIScriptFieldSnapshot,
        write: (UIScriptFieldBinding, UIValue) throws -> Void
    ) {
        for (name, mapping) in mappings {
            do {
                let slot: Slot
                if let existing = slots[name] {
                    slot = existing
                } else {
                    slot = Slot()
                    slots[name] = slot
                    context.bind(
                        name,
                        to: Binding(
                            get: { slot.value },
                            set: { value in
                                slot.value = value
                                slot.pending = value
                            }
                        )
                    )
                    context.scriptSlots[name] = slot
                }
                // Validate that the target still exists before consuming a queued UI edit.
                let snapshot = try read(mapping)
                if slot.owner != snapshot.owner {
                    slot.pending = nil
                    slot.owner = snapshot.owner
                }
                let value: UIValue
                if let pending = slot.pending {
                    slot.pending = nil
                    try write(mapping, pending)
                    value = try read(mapping).value
                } else {
                    value = snapshot.value
                }
                if slot.value != value {
                    let textUpdate = slot.value.string != nil && value.string != nil
                    let numberUpdate = slot.value.number?.isFinite == true && value.number?.isFinite == true
                    slot.value = value
                    if textUpdate || numberUpdate {
                        context.scriptValueChanged()
                    } else {
                        context.invalidate()
                    }
                }
                slot.lastError = nil
            } catch {
                let message = "UI input '\(name)': \(error.localizedDescription)"
                if let slot = slots[name] {
                    slot.pending = nil
                    if slot.value != .null {
                        slot.value = .null
                        context.invalidate()
                    }
                    if slot.lastError != message {
                        context.report(UIDiagnostic(message))
                        Logger(label: "org.adaengine.UIBindings").error("\(message)")
                        slot.lastError = message
                    }
                }
            }
        }
    }

    @Observable
    final class Slot {
        @ObservationIgnored private(set) var hasString = false
        @ObservationIgnored private(set) var numberSnapshot: Double?
        private(set) var lastNumber: Double = 0
        // Keep mounted labels readable if a script temporarily fails validation.
        private(set) var lastText = ""
        var value: UIValue = .null {
            didSet {
                hasString = value.string != nil
                numberSnapshot = value.number
                if let number = numberSnapshot, number.isFinite {
                    lastNumber = number
                }
                if let text = value.string {
                    lastText = text
                }
            }
        }
        var pending: UIValue?
        var owner: ObjectIdentifier?
        var lastError: String?
    }
}
