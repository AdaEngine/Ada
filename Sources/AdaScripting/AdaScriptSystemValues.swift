import AdaScriptCompilerCore
import struct Foundation.Data
import struct Foundation.UUID
import Gravity

/// Detached data only. Reference identities have meaning in their issuing session.
public indirect enum AdaScriptSystemValue: Sendable, Equatable, Encodable, AdaScriptDetachedValue {
    case null, bool(Bool), integer(Int64), number(Double), string(String)
    case array([Self]), object([String: Self]), bytes(Data), ticket(UUID), reference(UUID)

    public var string: String? {
        guard case let .string(value) = self else {
            return nil
        }
        return value
    }

    public var integer: Int64? {
        guard case let .integer(value) = self else {
            return nil
        }
        return value
    }

    public var data: Data? {
        guard case let .bytes(value) = self else {
            return nil
        }
        return value
    }

    public var array: [Self]? {
        guard case let .array(value) = self else {
            return nil
        }
        return value
    }

    public var ticket: UUID? {
        guard case let .ticket(value) = self else {
            return nil
        }
        return value
    }

    public subscript(_ key: String) -> Self? {
        guard case let .object(value) = self else {
            return nil
        }
        return value[key]
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        case .bytes, .reference, .ticket: throw AdaScriptError.invalidManifest("Opaque values cannot be serialized as JSON.")
        }
    }

    func matches(_ type: AdaScriptType) -> Bool {
        switch (self, type) {
        case (_, .any), (.integer, .int), (.number, .float), (.bool, .bool), (.string, .string),
             (.bytes, .named("Bytes")), (.ticket, .named("Ticket")), (.reference, .named("NativeHandle")):
            return true
        case let (.array(values), .list(element)):
            return values.allSatisfy { $0.matches(element) }
        default: return false
        }
    }
}

/// No script constructor, exposed storage or setters. The VM owns the box and never sees an OS address.
@GSExportable("__AdaSystemBox")
final class AdaScriptSystemBox {
    @GSExportableIgnore let value: AdaScriptSystemValue

    @GSExportableIgnore
    static func wrap(_ value: AdaScriptSystemValue) -> AdaScriptSystemBox {
        AdaScriptSystemBox(value)
    }

    private init(_ value: AdaScriptSystemValue) {
        self.value = value
    }
}

extension AdaScriptSystemValue {
    static let maximumBytes = 2 * 1_024 * 1_024

    static func detach(_ argument: GSValue, in vm: GravityVirtualMachine) -> Self? {
        unsafe AdaScriptUIValueBridge.detachedValue(argument, maximumNodes: 8_192, maximumStringBytes: maximumBytes) { raw, remaining in
            let value = unsafe GSValue(value: raw, in: vm)
            guard value.isInstance, let box = value.toObjectOf(AdaScriptSystemBox.self) else {
                return nil
            }
            let size = box.value.data?.count ?? 0
            guard size <= remaining else {
                return nil
            }
            remaining -= size
            return box.value
        }
    }

    func make(in vm: GravityVirtualMachine, tickets: [UUID: GSValue]) -> GSValue {
        switch self {
        case .null: return GSValue(nullIn: vm)
        case let .bool(value): return GSValue(boolean: value, in: vm)
        case let .integer(value): return GSValue(integer: Int(value), in: vm)
        case let .number(value): return GSValue(double: value, in: vm)
        case let .string(value): return GSValue(string: value, in: vm)
        case let .ticket(id): return tickets[id] ?? GSValue(nullIn: vm)
        case .reference, .bytes: return GSValue(value: AdaScriptSystemBox.wrap(self), in: vm)
        case let .array(values):
            return GSValue(newArrayIn: vm, items: values.map { $0.make(in: vm, tickets: tickets) as Any })
        case let .object(fields):
            let map = GSValue(newMapIn: vm, length: fields.count)
            for (key, value) in fields {
                let name = GSValue(string: key, in: vm)
                let child = value.make(in: vm, tickets: tickets)
                unsafe gravity_map_insert(nil, map.toGravityMap, name.value, child.value)
            }
            return map
        }
    }
}
