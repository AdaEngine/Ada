import Foundation

public struct AdaScriptSwiftProtocol: Codable, Equatable, Sendable {
    public struct Parameter: Codable, Equatable, Sendable {
        public let name: String
        public let type: String

        public init(_ name: String, _ type: String) {
            self.name = name
            self.type = type
        }
    }

    public struct Method: Codable, Equatable, Sendable {
        public let name: String
        public let parameters: [Parameter]
        public let result: String?
        public let isThrowing: Bool

        public init(_ name: String, parameters: [Parameter] = [], result: String? = nil, isThrowing: Bool = false) {
            self.name = name
            self.parameters = parameters
            self.result = result
            self.isThrowing = isThrowing
        }
    }

    public static let schemaPath = ".ada/swift-protocols.json"

    public static let noise2D = Self(id: "math.noise-2d", methods: [
        .init("sample", parameters: [.init("point", "Vector2"), .init("frequency", "Float")], result: "Float")
    ])

    /// Reads the plugin schema exported at the project root and adds engine contracts.
    public static func contracts(at projectRoot: URL) throws -> [Self] {
        let url = projectRoot.appendingPathComponent(schemaPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return [.noise2D] }
        let exported = try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
        return [.noise2D] + exported
    }

    public let id: String
    public let methods: [Method]

    public init(id: String, methods: [Method]) {
        self.id = id
        self.methods = methods
    }
}

public struct AdaScriptSwiftConformance: Equatable, Sendable {
    public let id: String
    public let protocolID: String
    public let className: String
    public let sourcePath: String
    public let range: AdaScriptSourceRange
}

public struct AdaScriptSwiftProtocolValidationError: Error, LocalizedError, CustomStringConvertible {
    public let diagnostics: [AdaScriptModuleDiagnostic]

    public init(diagnostics: [AdaScriptModuleDiagnostic]) {
        self.diagnostics = diagnostics
    }

    public var description: String {
        diagnostics.map { diagnostic in
            let start = diagnostic.range.start
            return "\(diagnostic.path):\(start.line + 1):\(start.utf16Column + 1): \(diagnostic.message)"
        }.joined(separator: "\n")
    }

    public var errorDescription: String? { description }
}

public enum AdaScriptSwiftProtocolAnalyzer {
    /// Throws positioned diagnostics for declarations that do not match installed contracts.
    public static func validate(
        sources: [AdaScriptCompilerSource], contracts: [AdaScriptSwiftProtocol], context: AdaScriptBuildContext = .init()
    ) throws {
        let diagnostics = analyze(sources: sources, contracts: contracts, context: context).diagnostics
        guard diagnostics.isEmpty else { throw AdaScriptSwiftProtocolValidationError(diagnostics: diagnostics) }
    }

    /// Reads @implements declarations and validates them against the host's exported schema.
    public static func analyze(
        sources: [AdaScriptCompilerSource], contracts: [AdaScriptSwiftProtocol], context: AdaScriptBuildContext = .init()
    ) -> (conformances: [AdaScriptSwiftConformance], diagnostics: [AdaScriptModuleDiagnostic]) {
        let selection: AdaScriptConditionalCompilation
        do {
            selection = try AdaScriptConditionalCompilation(sources: sources, context: context)
        } catch {
            return ([], [.init(message: error.message, path: error.path, range: error.range)])
        }
        let protocols = Dictionary(grouping: contracts, by: \.id)
        var conformances: [AdaScriptSwiftConformance] = []
        var diagnostics: [AdaScriptModuleDiagnostic] = []
        var seen = Set<String>()
        for source in selection.sources {
            let tree = AdaScriptSyntaxParser(source: source.source, path: source.path).parse().syntax
            for type in tree.types {
                for annotation in type.annotations where annotation.name == "implements" {
                    func diagnostic(_ message: String, at range: AdaScriptSourceRange = annotation.range) {
                        diagnostics.append(.init(message: message, path: source.path, range: range))
                    }
                    guard type.kind == .class else {
                        diagnostic("@implements applies to a class")
                        continue
                    }
                    guard annotation.problem == nil, annotation.values.count == 2,
                        case let .string(protocolID)? = annotation.positionalValues.first,
                        annotation.positionalValues.count == 1,
                        case let .string(implementationID)? = annotation.value(labelled: "id"),
                        !protocolID.isEmpty, !implementationID.isEmpty else {
                        diagnostic("@implements requires a protocol ID and an id for its implementation")
                        continue
                    }
                    guard let matches = protocols[protocolID], matches.count == 1, let contract = matches.first else {
                        diagnostic("Unregistered or ambiguous Swift protocol '\(protocolID)'")
                        continue
                    }
                    guard seen.insert(implementationID).inserted else {
                        diagnostic("Duplicate Swift protocol implementation ID '\(implementationID)'")
                        continue
                    }
                    let issues = contract.methods.compactMap { nameMismatch(in: type, requirement: $0) }
                    for issue in issues { diagnostic(issue.message, at: issue.range) }
                    if issues.isEmpty {
                        conformances.append(.init(
                            id: implementationID, protocolID: protocolID, className: type.name,
                            sourcePath: source.path, range: annotation.range
                        ))
                    }
                }
            }
        }
        return (conformances, diagnostics)
    }

    private static func nameMismatch(
        in type: AdaScriptTypeSyntax, requirement: AdaScriptSwiftProtocol.Method
    ) -> (message: String, range: AdaScriptSourceRange)? {
        let required = requirement.parameters.map { "\($0.name): \($0.type)" }.joined(separator: ", ")
        let signature = "\(requirement.name)(\(required))" + (requirement.result.map { " -> \($0)" } ?? "")
        let methods = type.functions.filter { $0.name == requirement.name }
        guard methods.count == 1, let method = methods.first else {
            return ("Class '\(type.name)' requires one method '\(signature)'", type.range)
        }
        let parameters = method.parameters.map {
            AdaScriptSwiftProtocol.Parameter($0.name, $0.declaredType?.displayName ?? "")
        }
        let result = method.returnType?.displayName
        guard !method.isAsync, !method.isStatic, parameters == requirement.parameters,
            (result == "Void" ? nil : result) == requirement.result else {
            return ("Expected a synchronous implementation of '\(signature)'", method.range)
        }
        return nil
    }
}
