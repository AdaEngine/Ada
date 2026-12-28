import Foundation

/// A metadata-only description of one Windows game extension.
public struct AdaScriptNativeExtensionAPI: Decodable, Equatable, Sendable {
    public enum Kind: String, Decodable, Equatable, Sendable {
        case void
        case bool
        case int
        case float
        case string

        public var scriptType: AdaScriptType {
            switch self {
            case .void: .void
            case .bool: .bool
            case .int: .int
            case .float: .float
            case .string: .string
            }
        }
    }

    public struct Parameter: Decodable, Equatable, Sendable {
        public let name: String
        public let type: Kind
    }

    public struct Method: Decodable, Equatable, Sendable {
        public let name: String
        public let documentation: String?
        public let parameters: [Parameter]
        public let result: Kind
    }

    public let revision: UInt32
    public let namespace: String
    public let methods: [Method]

    public enum Failure: String, LocalizedError {
        case invalidPackageID = "Invalid native extension package ID."
        case invalidDeclaration = "Invalid native extension API declaration."

        public var errorDescription: String? { rawValue }
    }

    public static let importFilename = "api.ada"

    public static func isPackageID(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        return id.utf8.count <= 80 && parts.count >= 2 && parts.allSatisfy { part in
            guard let first = part.utf8.first, (97...122).contains(first),
                  part.last != "-" else { return false }
            return part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 64 * 1024, let api = try? JSONDecoder().decode(Self.self, from: data),
              api.revision > 0, api.namespace.utf8.first.map({ (65...90).contains($0) }) == true,
              isIdentifier(api.namespace), !api.methods.isEmpty, api.methods.count <= 128,
              Set(api.methods.map(\.name)).count == api.methods.count else {
            throw Failure.invalidDeclaration
        }
        for method in api.methods {
            guard isIdentifier(method.name), (method.documentation?.utf8.count ?? 0) <= 1024,
                  method.parameters.count <= 16,
                  Set(method.parameters.map(\.name)).count == method.parameters.count,
                  method.parameters.allSatisfy({ isIdentifier($0.name) && $0.type != .void }) else {
                throw Failure.invalidDeclaration
            }
        }
        return api
    }

    public func module(packageID: String) throws -> AdaScriptCompilerSource {
        guard Self.isPackageID(packageID) else { throw Failure.invalidPackageID }
        let declarations = methods.map { method in
            let parameters = method.parameters.map { "\($0.name): \($0.type.scriptType.displayName)" }.joined(separator: ", ")
            let arguments = method.parameters.map(\.name).joined(separator: ", ")
            let result = method.result == .void ? "" : " -> \(method.result.scriptType.displayName)"
            let prefix = method.result == .void ? "" : "return "
            let documentation = (method.documentation ?? "").components(separatedBy: .newlines)
                .filter { !$0.isEmpty }.map { "    /// \($0)\n" }.joined()
            return """
                \(documentation)    static func \(method.name)(\(parameters))\(result) {
                        \(prefix)__adaNativeExtensions.invoke("\(packageID)", "\(method.name)", [\(arguments)]);
                    }
                """
        }
        let body = declarations.joined(separator: "\n\n")
        return AdaScriptCompilerSource(
            path: "Libraries/\(packageID)/\(Self.importFilename)",
            source: "class \(namespace) {\n\(body)\n}\n"
        )
    }

    private static let reserved: Set<String> = [
        "as", "break", "case", "class", "const", "constructor", "continue", "default", "do", "else", "extern",
        "false", "for", "func", "if", "import", "in", "init", "new", "null", "private", "public", "return",
        "self", "static", "struct", "super", "switch", "true", "var", "while"
    ]

    private static func isIdentifier(_ text: String) -> Bool {
        func letter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        guard let first = text.utf8.first, letter(first), text.utf8.count <= 64,
              !reserved.contains(text) else { return false }
        return text.utf8.dropFirst().allSatisfy { letter($0) || (48...57).contains($0) || $0 == 95 }
    }
}
