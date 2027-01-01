import Foundation

/// A complete selection. Consumers only receive a module after all its files have succeeded.
public struct AdaScriptConditionalCompilation: Sendable {
    public let sources: [AdaScriptCompilerSource]
    public let warnings: [AdaScriptConditionDiagnostic]
    private let hasPlatformDirective: Bool

    /// A host platform may give the wrong answer for either a directive or a callable's
    /// OS requirement. Product-only predicates are independent of the destination OS.
    public var requiresTargetPlatform: Bool {
        hasPlatformDirective || Self.containsRequirement(in: sources) { $0.isPlatform }
    }

    private static func containsRequirement(in sources: [AdaScriptCompilerSource], matching test: (AdaScriptRequirement.Subject) -> Bool) -> Bool {
        sources.contains { source in
            guard source.source.contains("@"), source.source.contains("available") else {
                return false
            }
            let document = AdaScriptSyntaxParser(source: source.source, path: source.path).parse()
            return AdaScriptAvailabilityFile(document).contracts.values.contains { contract in
                contract.requirements.contains { test($0.subject) }
            }
        }
    }

    /// A portable package may still contain destination checks. It is not a compilable module.
    public struct Transfer: Sendable {
        public let sources: [AdaScriptCompilerSource]
        let deferredPaths: Set<String>

        /// A method may need a receiver's SDK or deployment minimum even without a directive.
        public var requiresDestination: Bool {
            !deferredPaths.isEmpty || AdaScriptConditionalCompilation.containsRequirement(in: sources) { $0 != .studio }
        }

        /// Check only code present on every receiver. Never emit this partial projection.
        public func validateSharedCode(
            contracts: AdaScriptContractMode, typeChecking: AdaScriptTypeCheckingMode, nativeExtensions: [String: AdaScriptNativeExtensionAPI] = [:]
        ) throws {
            let shared = try sources.map { input -> AdaScriptCompilerSource in
                guard deferredPaths.contains(input.path) else {
                    return input
                }
                var selector = Selector(path: input.path, context: .init(), mode: .shared)
                return .init(path: input.path, source: try selector.select(input.source))
            }
            let checked = try AdaScriptContractReport.prepare(shared, mode: contracts)
            let graph = try AdaScriptModuleGraph(sources: checked)
            // A stable import can name a function whose implementation is selected on the device.
            let varyingModules = try Set(deferredPaths.map(AdaScriptModulePaths.canonicalSourcePath))
            try graph.validateImports(varyingModules: varyingModules)
            var environment = AdaScriptTypeEnvironment.standard
            // A schema may be incomplete while members are deferred. The type checker
            // can still verify explicit annotations and calls to shared declarations.
            if varyingModules.isEmpty {
                environment.register(schemas: try AdaScriptSchemaParser.parse(sources: checked))
            }
            let result = AdaScriptAnalyzer.analyzeSelected(checked, environment: environment, target: nil, nativeExtensions: nativeExtensions)
            try result.requireValidTypes(mode: typeChecking)
        }
    }

    public init(
        sources: [AdaScriptCompilerSource],
        context: AdaScriptBuildContext = .init()
    ) throws(AdaScriptConditionDiagnostic) {
        let result = try Self.select(sources, context: context, portable: false)
        self.sources = result.transfer.sources
        self.warnings = result.warnings
        self.hasPlatformDirective = result.usesPlatform
    }

    /// Resolve configuration and flags once on the sender. A transfer has no fixed receiver OS or SDK.
    public static func transfer(
        sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext
    ) throws(AdaScriptConditionDiagnostic) -> Transfer {
        try select(sources, context: context, portable: true).transfer
    }

    private static func select(
        _ sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext, portable: Bool
    ) throws(AdaScriptConditionDiagnostic) -> (transfer: Transfer, warnings: [AdaScriptConditionDiagnostic], usesPlatform: Bool) {
        try context.validate()
        guard sources.contains(where: { $0.source.utf8.contains(35) }) else {
            return (Transfer(sources: sources, deferredPaths: []), [], false)
        }
        var selected: [AdaScriptCompilerSource] = []
        var deferred = Set<String>()
        var usesPlatform = false
        var warnings: [AdaScriptConditionDiagnostic] = []
        for source in sources {
            guard source.source.contains("#if") || source.source.contains("#else") || source.source.contains("#endif") else {
                selected.append(source)
                continue
            }
            var selector = Selector(path: source.path, context: context, mode: portable ? .transfer : .target)
            let text = try selector.select(source.source)
            selected.append(.init(path: source.path, source: text))
            warnings.append(contentsOf: selector.warnings)
            if selector.requiresDestination { deferred.insert(source.path) }
            usesPlatform = usesPlatform || selector.usesPlatform
        }
        return (Transfer(sources: selected, deferredPaths: deferred), warnings, usesPlatform)
    }

    /// Apply the same selection when a source is also copied as an ordinary asset.
    public static func resource(
        at url: URL,
        path: String,
        context: AdaScriptBuildContext,
        portable: Bool = false,
        report: (AdaScriptConditionDiagnostic) -> Void = { _ in }
    ) throws -> Data {
        guard url.pathExtension.lowercased() == "ada" else {
            return try Data(contentsOf: url)
        }
        let input = try AdaScriptCompilerSource(path: path, source: String(contentsOf: url, encoding: .utf8))
        let result = try select([input], context: context, portable: portable)
        result.warnings.forEach(report)
        return Data(result.transfer.sources[0].source.utf8)
    }
}

private struct Selector {
    typealias Issue = AdaScriptConditionDiagnostic
    typealias Token = AdaScriptAnalysisToken
    enum Mode { case target, transfer, shared }

    private struct Group {
        let start: AdaScriptSourceRange
        let parentActive: Bool
        var matched = false
        var emittedCondition = false
        var hasElse = false
    }

    let path: String
    let context: AdaScriptBuildContext
    let mode: Mode
    private(set) var warnings: [Issue] = []
    private var stack: [Group] = []
    private var active = true
    private(set) var requiresDestination = false
    private(set) var usesPlatform = false

    init(path: String, context: AdaScriptBuildContext, mode: Mode) {
        self.path = path
        self.context = context
        self.mode = mode
    }

    mutating func select(_ source: String) throws(Issue) -> String {
        var lexer = AdaScriptAnalysisLexer(source: source)
        let tokens = lexer.lex()
        var result = Array(source)
        var cursor = 0
        var output = ""
        var copied = 0
        for index in tokens.indices where tokens[index].text == "#" && index + 1 < tokens.count {
            let hash = tokens[index]
            let name = tokens[index + 1]
            guard hash.endOffset == name.startOffset, ["if", "elseif", "else", "endif"].contains(name.text) else { continue }
            var start = hash.startOffset
            while start > cursor, !result[start - 1].isNewline, result[start - 1].isWhitespace { start -= 1 }
            guard start == 0 || result[start - 1].isNewline else { continue }
            var end = name.endOffset
            while end < result.count, !result[end].isNewline { end += 1 }
            var next = index + 2
            while next < tokens.count, tokens[next].startOffset < end, !tokens[next].text.hasPrefix("//") { next += 1 }
            // Blank entire lines. Character offsets, line endings and active UTF-16 columns survive.
            for position in (active ? start : cursor)..<end where !result[position].isNewline { result[position] = " " }
            var directive = name
            directive.range.start = hash.range.start
            if let replacement = try apply(directive, arguments: tokens[(index + 2)..<next]) {
                output.append(contentsOf: result[copied..<hash.startOffset])
                output += replacement
                copied = end
            }
            cursor = end
        }
        if let location = lexer.incompleteToken, cursor != 0 {
            throw Issue(path: path, range: location, message: "Unterminated string or comment in conditional source")
        }
        if let group = stack.last {
            throw Issue(path: path, range: group.start, message: "Missing #endif for this #if")
        }
        if copied == 0 {
            return String(result)
        }
        output.append(contentsOf: result[copied...])
        return output
    }

    /// A retained condition keeps later arms reachable until an unconditional match.
    /// A known true arm after a retained condition becomes its final fallback.
    private mutating func apply(_ directive: Token, arguments: ArraySlice<Token>) throws(Issue) -> String? {
        var parser = AdaScriptConditionParser(path: path, origin: directive.range, tokens: arguments, portable: mode != .target)
        let opening = directive.text == "if"
        if opening {
            guard stack.count < 64 else {
                throw Issue(path: path, range: directive.range, message: "Conditional compilation exceeds 64 nested groups")
            }
            stack.append(Group(start: directive.range, parentActive: active))
        }
        guard var group = stack.popLast() else {
            throw Issue(path: path, range: directive.range, message: "Unexpected #\(directive.text) without #if")
        }
        if directive.text == "endif" {
            try parser.requireEnd()
            active = group.parentActive
            return group.emittedCondition ? "#endif" : nil
        }
        guard !group.hasElse else {
            throw Issue(path: path, range: directive.range, message: "Unexpected #\(directive.text) after #else")
        }
        let outcome: AdaScriptConditionParser.Outcome
        if directive.text == "else" {
            try parser.requireEnd()
            group.hasElse = true
            outcome = .value(true)
        } else {
            outcome = try parser.condition(in: context)
        }

        defer { stack.append(group) }
        guard group.parentActive, !group.matched else {
            active = false
            return nil
        }
        warnings.append(contentsOf: parser.warnings)
        usesPlatform = usesPlatform || parser.usesPlatform
        switch outcome {
        case let .value(matches):
            active = matches
            group.matched = matches
            return matches && group.emittedCondition ? "#else" : nil
        case let .deferred(text):
            if mode == .shared {
                group.matched = true
                active = false
                return nil
            }
            let prefix = group.emittedCondition ? "#elseif " : "#if "
            group.emittedCondition = true
            requiresDestination = true
            active = true
            return prefix + text
        }
    }
}
