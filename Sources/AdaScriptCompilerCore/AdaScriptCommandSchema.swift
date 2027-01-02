import Foundation

/// A saved editor-side AdaScript function exposed as a project CLI command.
public struct AdaScriptCommandSchema: Equatable, Sendable {
    public struct Argument: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case string = "String"
            case int = "Int"
            case bool = "Bool"
        }

        public let name: String
        public let kind: Kind
    }

    public let group: String
    public let name: String
    public let description: String
    public let function: String
    public let sourcePath: String
    public let line: Int
    public let arguments: [Argument]
    public let usesScene: Bool

    public var location: String { "\(sourcePath):\(line)" }

    /// Reads declaration metadata without loading a VM or evaluating a project function.
    public static func discover(
        in source: AdaScriptCompilerSource, context: AdaScriptBuildContext = .init()
    ) throws -> [Self] {
        let source = try AdaScriptConditionalCompilation(sources: [source], context: context).sources[0]
        let parsed = AdaScriptSyntaxParser(source: source.source, path: source.path).parse()
        if let misplaced = parsed.syntax.annotationUses.first(where: { $0.name == "command" && $0.target != .function }) {
            throw Issue(path: source.path, line: misplaced.range.start.line + 1, message: "@command must annotate a free function.")
        }
        let declarations = try parsed.functions.compactMap { function -> Self? in
            let syntax = function.syntax
            guard let annotation = syntax.annotations.first(where: { $0.name == "command" }) else {
                return nil
            }
            let line = annotation.range.start.line + 1
            let roles = syntax.annotations.filter { $0.name != "available" && $0.name != "deprecated" }
            guard function.bodyRange != nil, !syntax.isAsync, !syntax.isStatic, roles.count == 1 else {
                throw Issue(path: source.path, line: line, message: "@command requires a synchronous free function with a body and no other roles.")
            }
            return try declaration(syntax, annotation: annotation, path: source.path, line: line)
        }
        let annotationCount = parsed.syntax.annotationUses.count { $0.name == "command" }
        guard annotationCount == declarations.count else {
            let line = parsed.syntax.annotationUses.first { $0.name == "command" }?.range.start.line ?? 0
            throw Issue(path: source.path, line: line + 1, message: "Invalid @command declaration.")
        }
        return declarations
    }

    private static func declaration(
        _ function: AdaScriptFunctionSyntax, annotation: AdaScriptAnnotationSyntax, path: String, line: Int
    ) throws -> Self {
        guard annotation.problem == nil, annotation.values.count == 3,
              case let .string(group)? = annotation.value(labelled: "group"),
              case let .string(name)? = annotation.value(labelled: "name"),
              case let .string(description)? = annotation.value(labelled: "description"),
              !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !description.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw Issue(path: path, line: line, message: "@command requires string arguments group, name and description.")
        }
        guard group.range(of: #"^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)*\z"#, options: .regularExpression) != nil,
              name.range(of: #"^[a-z][a-z0-9]*(-[a-z][a-z0-9]*)*\z"#, options: .regularExpression) != nil else {
            throw Issue(path: path, line: line, message: "Use a lowercase dot-separated group and a lowercase kebab-case command name.")
        }
        guard group != "editor", !group.hasPrefix("editor.") else {
            throw Issue(path: path, line: line, message: "The '\(group)' group is reserved for built-in Studio commands.")
        }

        let usesScene = function.parameters.first?.name == "editor"
        if usesScene, let context = function.parameters.first, context.declaredType != nil || context.hasDefaultValue {
            throw Issue(path: path, line: context.range.start.line + 1, message: "Declare the optional scene context as a bare first parameter named editor.")
        }
        var names: Set<String> = ["editor", "format", "project"]
        let arguments = try function.parameters.dropFirst(usesScene ? 1 : 0).map { parameter in
            let parameterLine = parameter.range.start.line + 1
            guard names.insert(parameter.name).inserted, !parameter.hasDefaultValue else {
                throw Issue(path: path, line: parameterLine, message: "Command parameter '\(parameter.name)' is reserved, repeated or has a default value.")
            }
            let kind: Argument.Kind
            switch parameter.declaredType {
            case .string: kind = .string
            case .int: kind = .int
            case .bool: kind = .bool
            default:
                throw Issue(path: path, line: parameterLine, message: "Command parameter '\(parameter.name)' needs type String, Int or Bool.")
            }
            return Argument(name: parameter.name, kind: kind)
        }
        return Self(
            group: group,
            name: name,
            description: description,
            function: function.name,
            sourcePath: path,
            line: line,
            arguments: arguments,
            usesScene: usesScene
        )
    }

    private struct Issue: LocalizedError {
        let path: String
        let line: Int
        let message: String

        var errorDescription: String? { "\(path):\(line): \(message)" }
    }
}
