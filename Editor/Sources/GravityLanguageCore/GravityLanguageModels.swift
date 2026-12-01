import AdaScriptCompilerCore
import Foundation

public struct GravitySourcePosition: Equatable, Hashable, Sendable {
    public var line: Int
    public var utf16Column: Int

    public init(line: Int, utf16Column: Int) {
        self.line = line
        self.utf16Column = utf16Column
    }
}

public struct GravitySourceRange: Equatable, Hashable, Sendable {
    public var start: GravitySourcePosition
    public var end: GravitySourcePosition

    public init(start: GravitySourcePosition, end: GravitySourcePosition) {
        self.start = start
        self.end = end
    }

    public func contains(_ position: GravitySourcePosition) -> Bool {
        start <= position && position <= end
    }
}

extension GravitySourcePosition: Comparable {
    public static func < (lhs: GravitySourcePosition, rhs: GravitySourcePosition) -> Bool {
        lhs.line == rhs.line ? lhs.utf16Column < rhs.utf16Column : lhs.line < rhs.line
    }
}

public enum GravitySymbolKind: Int, Equatable, Hashable, Sendable {
    case method = 6
    case property = 7
    case field = 8
    case function = 12
    case variable = 13
    case constant = 14
    case string = 15
    case number = 16
    case boolean = 17
    case array = 18
    case `class` = 5
    case `struct` = 23
    case `enum` = 10
}

public struct GravitySymbol: Equatable, Hashable, Sendable {
    public var name: String
    public var kind: GravitySymbolKind
    public var detail: String
    public var range: GravitySourceRange
    public var selectionRange: GravitySourceRange
    public var members: [Self]

    public init(
        name: String,
        kind: GravitySymbolKind,
        detail: String,
        range: GravitySourceRange,
        selectionRange: GravitySourceRange? = nil,
        members: [Self] = []
    ) {
        self.name = name
        self.kind = kind
        self.detail = detail
        self.range = range
        self.selectionRange = selectionRange ?? range
        self.members = members
    }
}

public struct GravityDefinition: Equatable, Hashable, Sendable {
    public var uri: String
    public var range: GravitySourceRange
    public var selectionRange: GravitySourceRange

    public init(uri: String, range: GravitySourceRange, selectionRange: GravitySourceRange) {
        self.uri = uri
        self.range = range
        self.selectionRange = selectionRange
    }
}

public struct GravityReferenceGroup: Equatable, Sendable {
    public let name: String
    public let range: GravitySourceRange
    public let references: [GravityDefinition]
}

public enum GravityCompletionKind: Int, Equatable, Hashable, Sendable {
    case method = 2
    case function = 3
    case variable = 6
    case `class` = 7
    case property = 10
    case keyword = 14
    case snippet = 15
    case `struct` = 22
    case `enum` = 13
}

public struct GravityCompletion: Equatable, Hashable, Sendable {
    public var label: String
    public var detail: String
    public var insertText: String
    public var kind: GravityCompletionKind
    public var replacementRange: GravitySourceRange
    public var sortText: String

    public init(
        label: String,
        detail: String,
        insertText: String,
        kind: GravityCompletionKind,
        replacementRange: GravitySourceRange,
        sortText: String
    ) {
        self.label = label
        self.detail = detail
        self.insertText = insertText
        self.kind = kind
        self.replacementRange = replacementRange
        self.sortText = sortText
    }
}

/// One runtime-provided host constructor shared by completion, hover and
/// signature help. The language core stays independent from AdaEngine runtime
/// types; AdaEditor supplies this catalog from registered components.
public struct GravityHostConstructor: Equatable, Hashable, Sendable {
    public var name: String
    public var parameters: [String]

    public init(name: String, parameters: [String]) {
        self.name = name
        self.parameters = parameters
    }

    public var signature: String {
        let arguments = parameters.map { "\($0):" }.joined(separator: ", ")
        return "\(name)(\(arguments)) -> Component"
    }
}

public enum GravitySemanticTokenKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case type
    case `class`
    case `enum`
    case property
    case method
    case function
    case variable
    case parameter
    case keyword
    case string
    case number
    case comment
    case macro
}

public struct GravitySemanticToken: Equatable, Hashable, Sendable {
    public var kind: GravitySemanticTokenKind
    public var range: GravitySourceRange

    public init(kind: GravitySemanticTokenKind, range: GravitySourceRange) {
        self.kind = kind
        self.range = range
    }
}

public struct GravityHover: Equatable, Hashable, Sendable {
    public var contents: String
    public var range: GravitySourceRange

    public init(contents: String, range: GravitySourceRange) {
        self.contents = contents
        self.range = range
    }
}

public struct GravitySignatureHelp: Equatable, Hashable, Sendable {
    public var activeParameter: Int
    public var label: String

    public init(activeParameter: Int, label: String) {
        self.activeParameter = activeParameter
        self.label = label
    }
}

public enum GravityDiagnosticSeverity: Int, Equatable, Hashable, Sendable {
    case error = 1
    case warning = 2
}

public struct GravityDiagnostic: Equatable, Hashable, Sendable {
    /// Stable rule identifier for style diagnostics; compiler diagnostics may omit it.
    public var code: String?
    public var message: String
    public var range: GravitySourceRange
    public var severity: GravityDiagnosticSeverity

    public init(message: String, range: GravitySourceRange, severity: GravityDiagnosticSeverity = .error, code: String? = nil) {
        self.code = code
        self.message = message
        self.range = range
        self.severity = severity
    }
}

public struct GravityQuickFix: Equatable, Sendable {
    public var diagnostic: GravityDiagnostic
    public var title: String
    public var replacementRange: GravitySourceRange
    public var newText: String

    public init(diagnostic: GravityDiagnostic, title: String, replacementRange: GravitySourceRange, newText: String) {
        self.diagnostic = diagnostic
        self.title = title
        self.replacementRange = replacementRange
        self.newText = newText
    }
}

public struct GravityImport: Equatable, Hashable, Sendable {
    /// Local name to declared name, for `import { Declared as Local }`.
    public var aliases: [String: String]
    public var names: [String]
    public var namespace: String?
    public var path: String
    public var range: GravitySourceRange

    public init(
        aliases: [String: String] = [:],
        names: [String],
        namespace: String? = nil,
        path: String,
        range: GravitySourceRange
    ) {
        self.aliases = aliases
        self.names = names
        self.namespace = namespace
        self.path = path
        self.range = range
    }

    /// The names this import introduces in the importing file.
    public var localNames: [String] {
        let renamed = Dictionary(uniqueKeysWithValues: aliases.map { ($0.value, $0.key) })
        return names.map { renamed[$0] ?? $0 } + (namespace.map { [$0] } ?? [])
    }
}

public struct GravityDocumentAnalysis: Equatable, Sendable {
    public var diagnostics: [GravityDiagnostic]
    public var imports: [GravityImport]
    public var symbols: [GravitySymbol]

    public init(
        diagnostics: [GravityDiagnostic],
        imports: [GravityImport] = [],
        symbols: [GravitySymbol]
    ) {
        self.diagnostics = diagnostics
        self.imports = imports
        self.symbols = symbols
    }
}

extension AdaScriptSourceRange {
    var gravityRange: GravitySourceRange {
        GravitySourceRange(
            start: GravitySourcePosition(line: start.line, utf16Column: start.utf16Column),
            end: GravitySourcePosition(line: end.line, utf16Column: end.utf16Column)
        )
    }
}

extension AdaScriptImportSyntax {
    var gravityImport: GravityImport {
        switch kind {
        case let .selected(bindings):
            GravityImport(
                aliases: Dictionary(bindings.compactMap { binding in binding.alias.map { ($0, binding.name) } }, uniquingKeysWith: { first, _ in first }),
                names: bindings.map(\.name),
                path: path,
                range: range.gravityRange
            )
        case let .namespace(alias):
            GravityImport(names: [], namespace: alias, path: path, range: range.gravityRange)
        }
    }
}
