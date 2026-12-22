import Foundation

enum EditorComponentFieldCoding: Equatable, Sendable {
    case standard, enumCase, json, unsignedInteger, vectorObject, spriteImageMode, spriteAnchorPreset, spriteSize, shaderGraphPath, shaderGraphValue
    /// A Boolean that may be left unset. The field is an enumeration whose first case stands for the unset value;
    /// choosing it removes the key from the payload, and "true" or "false" store a Boolean.
    case optionalBool
}

extension EditorComponentField {
    func storedValue(in payload: EditorComponentPayload) -> EditorSceneValue? {
        valuePath.isEmpty ? payload[key] : EditorSceneValue.object(payload).value(at: valuePath[...])
    }

    /// The enumeration case shown for an unset ``EditorComponentFieldCoding/optionalBool`` field.
    var unsetCase: String {
        guard case let .enumeration(cases) = kind else {
            return ""
        }
        return cases.first ?? ""
    }

    func optionalBoolDisplayValue(in payload: EditorComponentPayload) -> String {
        guard let value = storedValue(in: payload)?.boolValue else {
            return unsetCase
        }
        return value ? "true" : "false"
    }

    /// How agent tools describe the field. An optional Boolean is described by its stored values,
    /// not by the dropdown cases, which include the unset case that is never written to the payload.
    var agentDescription: [String: Any] {
        var description: [String: Any] = ["name": key, "kind": String(describing: kind), "editable": isEditable]
        if coding == .optionalBool {
            description["kind"] = "optionalBool"
            description["values"] = ["true", "false"]
            description["unset"] = "Omit the key to leave the value unset; the component description says what an unset value does."
        }
        return description
    }

    /// Stores "true" or "false"; any other value, the unset case included, removes the top-level key.
    func writeOptionalBool(_ rawValue: String, to payload: inout EditorComponentPayload) {
        assert(valuePath.isEmpty, "An optional Boolean is a top-level payload key")
        payload[key] = switch rawValue {
        case "true": .bool(true)
        case "false": .bool(false)
        default: nil
        }
    }
}

extension EditorSceneValue {
    var jsonString: String {
        guard let data = try? JSONEncoder().encode(self) else {
            return ""
        }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    func value(at path: ArraySlice<String>) -> Self? {
        guard let key = path.first else {
            return self
        }
        switch self {
        case let .object(object): return object[key]?.value(at: path.dropFirst())
        case let .array(values):
            guard let index = Int(key), values.indices.contains(index) else {
                return nil
            }
            return values[index].value(at: path.dropFirst())
        default: return nil
        }
    }

    mutating func setValue(_ value: Self, at path: ArraySlice<String>) {
        guard let key = path.first else {
            self = value
            return
        }
        if case var .array(values) = self, let index = Int(key), values.indices.contains(index) {
            values[index].setValue(value, at: path.dropFirst())
            self = .array(values)
        } else {
            var object: [String: Self] =
                if case let .object(current) = self {
                    current
                } else {
                    [:]
                }
            var child = object[key] ?? .object([:])
            child.setValue(value, at: path.dropFirst())
            object[key] = child
            self = .object(object)
        }
    }
}
