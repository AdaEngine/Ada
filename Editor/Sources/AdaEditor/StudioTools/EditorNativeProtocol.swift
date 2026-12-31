import AdaScripting
import Foundation

extension EditorSystemManifest.Module {
    typealias Failure = EditorStudioPluginManifest.Failure

    /// A declaration is a closed set of fixed-width calls. A destructor is a
    /// table entry, but cannot be dispatched through native.call.
    func validate() throws {
        guard (1...64).contains(functions.count), Set(functions.map(\.id)).count == functions.count,
              dependencies.count <= 16, Set(dependencies).count == dependencies.count,
              !dependencies.contains(library) else { throw Failure.manifest }
        for function in functions {
            guard EditorSystemManifest.validID(function.id), function.arguments.count <= 16,
                  function.arguments.allSatisfy({ Self.validType($0, input: true) }),
                  Self.validType(function.result, input: false) else { throw Failure.manifest }
            if function.result.hasPrefix("ptr:") {
                guard let name = function.release, let release = functions.first(where: { $0.id == name }),
                      release.arguments == [function.result], release.result == "void",
                      function.writable != true || function.sized == true else { throw Failure.manifest }
            } else {
                guard function.release == nil, function.sized == nil, function.nullable == nil, function.writable == nil else {
                    throw Failure.manifest
                }
            }
        }
    }

    private static func validType(_ name: String, input: Bool) -> Bool {
        if ["bool", "i32", "u32", "i64", "f32", "f64", "bytes", "utf8"].contains(name) {
            return true
        }
        if name == "void" {
            return !input
        }
        let type = input && name.hasPrefix("?") ? String(name.dropFirst()) : name
        return type.hasPrefix("ptr:") && EditorSystemManifest.validID(String(type.dropFirst(4)))
    }
}

extension EditorSystemManifest.Module.Function {
    var signature: String {
        var value = "(" + arguments.joined(separator: ",") + ")->" + result
        if let release { value += " owned:" + release }
        if sized == true { value += " sized" }
        if writable == true { value += " writable" }
        if nullable == true { value += " nullable" }
        return value
    }
}

#if (os(Windows) || os(Linux)) && arch(x86_64)
/// Tagged values preserve integer widths and distinguish an empty byte span,
/// a null pointer and a transport failure. Pointer identities are per process.
enum EditorNativeProtocol {
    static let marker = "--ada-studio-native-helper"
    static let maxFrame = 2_097_152
    static let maxBytes = 1_048_576
    typealias Failure = EditorSystemError

    enum Value: Codable, Sendable {
        case null, boolean(Bool), integer(Int64), number(Double), text(String), bytes(Data), reference(UUID)

        init(_ value: AdaScriptSystemValue) throws {
            switch value {
            case .null: self = .null
            case .bool(let value): self = .boolean(value)
            case .integer(let value): self = .integer(value)
            case .number(let value) where value.isFinite: self = .number(value)
            case .string(let value) where value.utf8.count <= maxBytes: self = .text(value)
            case .bytes(let value) where value.count <= maxBytes: self = .bytes(value)
            case .reference(let id): self = .reference(id)
            default: throw Failure.wrongType
            }
        }

        var detached: AdaScriptSystemValue {
            switch self {
            case .null: .null
            case .boolean(let value): .bool(value)
            case .integer(let value): .integer(value)
            case .number(let value): .number(value)
            case .text(let value): .string(value)
            case .bytes(let value): .bytes(value)
            case .reference(let id): .reference(id)
            }
        }
    }

    struct Bootstrap: Codable, Sendable {
        let root: URL
        let release: String
        let publisher: Data
        let plugin: String
        let module: String
        let stage: URL
    }

    enum Command: Codable, Sendable {
        case open(Bootstrap)
        case call(String, [Value])
        case read(UUID, Int64, Int64)
        case write(UUID, Int64, Data)
        case subview(UUID, Int64, Int64, Bool)
        case release(UUID)
        case shutdown
    }

    enum Reply: Codable, Sendable {
        case result(Value)
        case failure(String)
    }

    static func packet(_ value: some Encodable) throws -> Data {
        let data = try JSONEncoder().encode(value)
        guard data.count <= maxFrame else { throw Failure.limit }
        var length = UInt32(data.count).littleEndian
        var message = withUnsafeBytes(of: &length) { Data($0) }
        message.append(data)
        return message
    }

    static func length(_ header: Data) throws -> Int {
        guard header.count == 4 else { throw Failure.crash }
        let count = header.reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard count > 0, count <= maxFrame else { throw Failure.malformed }
        return count
    }
}
#endif
