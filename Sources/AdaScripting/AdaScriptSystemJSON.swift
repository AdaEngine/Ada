import Foundation

/// Data-only JSON. Integer tokens never pass through a floating-point representation.
/// Count UTF-8 bytes from the start of the input, including whitespace.
public struct AdaScriptSystemJSON {
    typealias Value = AdaScriptSystemValue

    public struct Failure: Error, Sendable {
        public let offset: Int
        public let code: String
    }

    private let bytes: [UInt8]
    private var offset = 0
    private var remaining = 8_192

    public static func parse(_ text: String) throws -> AdaScriptSystemValue {
        guard text.utf8.count <= Value.maximumBytes else { throw Failure(offset: 0, code: "tooLarge") }
        var reader = Self(bytes: Array(text.utf8))
        let result = try reader.value(depth: 0)
        reader.skipWhitespace()
        guard reader.offset == reader.bytes.count else { throw reader.error() }
        return result
    }

    static func convert(_ operation: String, _ input: Value) -> Value {
        do {
            let result: Value
            if operation == "json.parse", let text = input.string {
                result = try parse(text)
            } else {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                let data = try encoder.encode(input)
                guard data.count <= Value.maximumBytes else { throw Failure(offset: 0, code: "tooLarge") }
                guard let text = String(bytes: data, encoding: .utf8) else { throw Failure(offset: 0, code: "invalidString") }
                result = .string(text)
            }
            return .object(["ok": .bool(true), "value": result])
        } catch {
            let failure = error as? Failure
            return .object([
                "ok": .bool(false), "code": .string(failure?.code ?? "notJSON"),
                "offset": .integer(Int64(failure?.offset ?? 0)), "value": .null
            ])
        }
    }

    private func error(_ code: String = "invalidJSON") -> Failure { Failure(offset: offset, code: code) }

    private var current: UInt8? { offset < bytes.count ? bytes[offset] : nil }

    private mutating func take(_ byte: UInt8) -> Bool {
        guard current == byte else {
            return false
        }
        offset += 1
        return true
    }

    private mutating func skipWhitespace() {
        while let byte = current, byte == 32 || byte == 9 || byte == 10 || byte == 13 { offset += 1 }
    }

    private mutating func value(depth: Int) throws -> Value {
        skipWhitespace()
        guard remaining > 0, depth < 64 else { throw error("tooLarge") }
        remaining -= 1
        switch current {
        case 123: return try object(depth: depth)
        case 91: return try list(depth: depth)
        case 34: return .string(try string())
        case 110: return try literal("null", .null)
        case 116: return try literal("true", .bool(true))
        case 102: return try literal("false", .bool(false))
        default: return try number()
        }
    }

    private mutating func literal(_ text: String, _ value: Value) throws -> Value {
        for byte in text.utf8 where !take(byte) { throw error() }
        return value
    }

    private mutating func object(depth: Int) throws -> Value {
        offset += 1
        skipWhitespace()
        var fields: [String: Value] = [:]
        if take(125) {
            return .object(fields)
        }
        repeat {
            skipWhitespace()
            let key = try string()
            skipWhitespace()
            guard fields[key] == nil, take(58) else { throw error() }
            remaining -= 1
            fields[key] = try value(depth: depth + 1)
            skipWhitespace()
        } while take(44)
        guard take(125) else { throw error() }
        return .object(fields)
    }

    private mutating func list(depth: Int) throws -> Value {
        offset += 1
        skipWhitespace()
        var items: [Value] = []
        if take(93) {
            return .array(items)
        }
        repeat {
            items.append(try value(depth: depth + 1))
            skipWhitespace()
        } while take(44)
        guard take(93) else { throw error() }
        return .array(items)
    }

    private mutating func string() throws -> String {
        let start = offset
        guard take(34) else { throw error() }
        var escaped = false
        while let byte = current, byte >= 32 {
            if take(34) {
                if !escaped, let result = String(bytes: bytes[(start + 1)..<(offset - 1)], encoding: .utf8) {
                    return result
                }
                guard let text = try? JSONDecoder().decode(String.self, from: Data(bytes[start..<offset])) else {
                    throw Failure(offset: start, code: "invalidString")
                }
                return text
            }
            if take(92) {
                escaped = true
                guard current != nil else { throw error() }
            }
            offset += 1
        }
        throw error()
    }

    private mutating func digits() throws {
        let start = offset
        while let byte = current, (48...57).contains(byte) { offset += 1 }
        guard offset > start else { throw error() }
    }

    private mutating func number() throws -> Value {
        let start = offset
        _ = take(45)
        if !take(48) { try digits() }
        let fraction = take(46)
        if fraction { try digits() }
        let exponent = take(69) || take(101)
        if exponent {
            _ = take(43) || take(45)
            try digits()
        }
        guard let text = String(bytes: bytes[start..<offset], encoding: .utf8) else { throw error() }
        if fraction || exponent {
            if let value = Double(text), value.isFinite {
                return .number(value)
            }
        } else if let value = Int64(text) {
            return .integer(value)
        }
        throw Failure(offset: start, code: "numberOutOfRange")
    }
}
