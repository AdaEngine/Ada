import AdaUI
import Foundation
import Gravity

protocol AdaScriptDetachedValue {
    static var null: Self { get }
    static func bool(_ value: Bool) -> Self
    static func integer(_ value: Int64) -> Self
    static func number(_ value: Double) -> Self
    static func string(_ value: String) -> Self
    static func array(_ values: [Self]) -> Self
    static func object(_ values: [String: Self]) -> Self

    var string: String? { get }
}

extension UIValue: AdaScriptDetachedValue {
    static func integer(_ value: Int64) -> Self {
        .number(Double(value))
    }
}

private indirect enum AdaScriptJSONValue: AdaScriptDetachedValue, Encodable {
    case null, bool(Bool), integer(Int64), number(Double), string(String), array([Self]), object([String: Self])

    var string: String? {
        guard case let .string(value) = self else {
            return nil
        }
        return value
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }
}

/// All calls run inside AdaScriptRuntimeCoordinator's lock. Raw VM values only exist
/// during this synchronous conversion; factories receive the detached UIValue result.
enum AdaScriptUIValueBridge {
    static func make(_ value: UIValue, in vm: GravityVirtualMachine) -> GSValue {
        switch value {
        case .null: return GSValue(nullIn: vm)
        case let .bool(value): return GSValue(boolean: value, in: vm)
        case let .number(value): return GSValue(double: value, in: vm)
        case let .string(value): return GSValue(string: value, in: vm)
        case let .array(values): return GSValue(newArrayIn: vm, items: values.map { make($0, in: vm) as Any })
        case let .object(values):
            let result = GSValue(newMapIn: vm, length: values.count)
            for (key, value) in values {
                let key = GSValue(string: key, in: vm)
                let value = make(value, in: vm)
                // gravity_map_insert does not use its VM argument (also passed as NULL by Gravity's decoder).
                unsafe gravity_map_insert(nil, result.toGravityMap, key.value, value.value)
            }
            return result
        }
    }

    static func detached(_ value: GSValue, maximumNodes: Int = .max, maximumStringBytes: Int = .max) -> UIValue? {
        detachedValue(value, maximumNodes: maximumNodes, maximumStringBytes: maximumStringBytes)
    }

    static func detachedJSON(_ value: GSValue, maximumNodes: Int, maximumStringBytes: Int) throws -> Data? {
        let detached: AdaScriptJSONValue? = detachedValue(value, maximumNodes: maximumNodes, maximumStringBytes: maximumStringBytes)
        return try detached.map { try JSONEncoder().encode($0) }
    }

    static func detachedValue<Value: AdaScriptDetachedValue>(
        _ value: GSValue,
        maximumNodes: Int,
        maximumStringBytes: Int,
        opaque: ((gravity_value_t, inout Int) -> Value?)? = nil
    ) -> Value? {
        var nodes = maximumNodes
        var bytes = maximumStringBytes
        return unsafe detach(value.value, depth: 0, nodes: &nodes, bytes: &bytes, opaque: opaque)
    }

    private static func detach<Value: AdaScriptDetachedValue>(
        _ value: gravity_value_t,
        depth: Int,
        nodes: inout Int,
        bytes: inout Int,
        opaque: ((gravity_value_t, inout Int) -> Value?)?
    ) -> Value? {
        guard depth < 64, nodes > 0 else {
            return nil
        }
        nodes -= 1
        if unsafe gravity_value_isa_null(value) {
            return .null
        }
        if unsafe gravity_value_isa_bool(value) {
            return .bool(value.n != 0)
        }
        if unsafe gravity_value_isa_int(value) {
            return .integer(value.n)
        }
        if unsafe gravity_value_isa_float(value) {
            return value.f.isFinite ? .number(value.f) : nil
        }
        if unsafe gravity_value_isa_string(value), let string = unsafe gravity_cast_value_as_string(value),
            let pointer = unsafe gravity_cast_value_as_cString(value) {
            let count = unsafe Int(string.pointee.len)
            guard count <= bytes else {
                return nil
            }
            bytes -= count
            let contents = unsafe UnsafeBufferPointer(start: UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self), count: count)
            return .string(unsafe String(decoding: contents, as: Unicode.UTF8.self))
        }
        if unsafe gravity_value_isa_list(value) {
            var values: [Value] = []
            let count = unsafe gravity_list_count(value)
            guard count <= nodes else {
                return nil
            }
            for index in 0..<count {
                guard let child: Value = unsafe detach(
                    gravity_list_get_value_at_index(value, Int32(index)), depth: depth + 1, nodes: &nodes, bytes: &bytes, opaque: opaque
                ) else {
                    return nil
                }
                values.append(child)
            }
            return .array(values)
        }
        if unsafe gravity_value_isa_map(value), let map = unsafe gravity_cast_value_as_map(value) {
            // Bound the temporary inventory too. Shared subgraphs are charged again at each expansion.
            var inventory: (entries: [(gravity_value_t, gravity_value_t)], limit: Int, overflow: Bool) = ([], nodes / 2, false)
            unsafe withUnsafeMutablePointer(to: &inventory) { pointer in
                gravity_hash_iterate(
                    map.pointee.hash,
                    { _, key, value, storage in
                        guard let storage else {
                            return
                        }
                        let inventory = storage.assumingMemoryBound(to: (entries: [(gravity_value_t, gravity_value_t)], limit: Int, overflow: Bool).self)
                        if inventory.pointee.entries.count < inventory.pointee.limit {
                            inventory.pointee.entries.append((key, value))
                        } else {
                            inventory.pointee.overflow = true
                        }
                    },
                    pointer
                )
            }
            guard !inventory.overflow else {
                return nil
            }
            var result: [String: Value] = [:]
            for (key, value) in inventory.entries {
                let keyValue: Value? = unsafe detach(key, depth: depth + 1, nodes: &nodes, bytes: &bytes, opaque: opaque)
                guard let key = keyValue?.string,
                    let value: Value = unsafe detach(value, depth: depth + 1, nodes: &nodes, bytes: &bytes, opaque: opaque) else {
                    return nil
                }
                result[key] = value
            }
            return .object(result)
        }
        return opaque?(value, &bytes)
    }
}
