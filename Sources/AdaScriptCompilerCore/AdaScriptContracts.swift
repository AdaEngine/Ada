import Foundation

/// Project policy, independent of dynamic/strict type checking.
public enum AdaScriptContractMode: String, Codable, CaseIterable, Sendable {
    case auto, project, off
}

public struct AdaScriptContractReport: Sendable {
    public let findings: [AdaScriptDraftAnalysis.Finding]
    public let enabledPaths: [String]
    public let declarations: [String: [String]]

    public struct Failure: Error, CustomStringConvertible, Sendable, LocalizedError {
        public let description: String
        /// Preserve the source ranges for tooling that presents a diagnostic for each error.
        public let findings: [AdaScriptDraftAnalysis.Finding]
        public var errorDescription: String? { description }

        init(description: String, findings: [AdaScriptDraftAnalysis.Finding] = []) {
            self.description = description
            self.findings = findings
        }
    }

    public func requireValid() throws {
        let errors = findings.filter(\.blocking)
        guard errors.isEmpty else {
            throw Failure(description: errors.map { item in
                let location = "\(item.path ?? ""):\((item.range?.start.line ?? 0) + 1):"
                if item.category.hasPrefix("lifetime.") {
                    let column = (item.range?.start.utf16Column ?? 0) + 1
                    return "\(location)\(column): [\(item.category)] \(item.message)"
                }
                return "\(location) \(item.message)"
            }.joined(separator: "\n"), findings: errors)
        }
    }

    public static func analyze(
        sources: [AdaScriptCompilerSource], mode: AdaScriptContractMode = .auto, context: AdaScriptBuildContext = .init()
    ) -> Self {
        do {
            return analyzeSelected(try AdaScriptConditionalCompilation(sources: sources, context: context).sources, mode: mode)
        } catch {
            return Self(findings: [error.finding], enabledPaths: [], declarations: [:])
        }
    }

    private static func analyzeSelected(_ sources: [AdaScriptCompilerSource], mode: AdaScriptContractMode) -> Self {
        let lifetimes = AdaScriptLifetimeAnalysis.analyze(sources)
        let mandatory = lifetimes?.findings ?? []
        guard mode != .off, sources.contains(where: { containsAnnotation($0.source) }) else {
            return Self(findings: mandatory, enabledPaths: mode == .project ? sources.map(\.path).sorted() : [], declarations: [:])
        }
        let program = ContractProgram()
        program.regionalAllocations = lifetimes?.allocations ?? [:]
        for source in sources.sorted(by: { $0.path < $1.path }) { program.collect(source, mode: mode) }
        program.check()
        return Self(findings: mandatory + program.findings, enabledPaths: program.enabled.sorted(), declarations: program.declarations)
    }

    /// Validate once against the authored module before passing it to a policy-blind runtime.
    public static func prepare(
        _ sources: [AdaScriptCompilerSource], mode: AdaScriptContractMode, context: AdaScriptBuildContext = .init()
    ) throws -> [AdaScriptCompilerSource] {
        let sources = try AdaScriptConditionalCompilation(sources: sources, context: context).sources
        let report = analyzeSelected(sources, mode: mode)
        try report.requireValid()
        return sources.map { .init(path: $0.path, source: erase($0.source)) }
    }

    static let annotations: Set<String> = ["contracts", "requires", "ensures", "pure", "noAlloc"]

    static func containsAnnotation(_ source: String) -> Bool {
        source.contains("@") && annotations.contains { source.contains($0) }
    }

    /// Keep source positions and line endings stable for subsequent lowerers.
    public static func erase(_ source: String) -> String {
        guard containsAnnotation(source) else {
            return source
        }
        var lexer = AdaScriptAnalysisLexer(source: source)
        let tokens = lexer.lex().filter { $0.kind != .comment }
        var result = Array(source)
        for index in tokens.indices where tokens[index].text == "@" && index + 1 < tokens.count && annotations.contains(tokens[index + 1].text) {
            var end = index + 1
            if end + 1 < tokens.count, tokens[end + 1].text == "(" {
                guard let close = ContractProgram.match(tokens, end + 1) else { continue }
                end = close
            }
            for offset in tokens[index].startOffset..<tokens[end].endOffset where !result[offset].isNewline {
                result[offset] = " "
            }
        }
        return String(result)
    }
}

/// A short-lived, per-analysis symbol table. Never retain across project revisions.
final class ContractProgram {
    struct Clause {
        let annotation: AdaScriptAnnotationSyntax
        let expression: ContractExpr
        let text: String
    }

    struct Function {
        let path: String
        let syntax: AdaScriptFunctionSyntax
        let body: Range<Int>
        let clauses: [Clause]
        var key: String { path + ":" + syntax.name }
        var requirements: [Clause] { clauses.filter { $0.annotation.name == "requires" } }
        var guarantees: [Clause] { clauses.filter { $0.annotation.name == "ensures" } }
    }

    var documents: [String: AdaScriptParsedDocument] = [:]
    var regionalAllocations: [String: Set<Int>] = [:]
    var functions: [Function] = []
    var symbols: [String: Function] = [:]
    var enabled = Set<String>()
    var findings: [AdaScriptDraftAnalysis.Finding] = []
    var declarations: [String: [String]] = [:]

    static func match(_ tokens: [ContractToken], _ open: Int) -> Int? {
        guard tokens.indices.contains(open), let closing = ["(": ")", "{": "}", "[": "]"][tokens[open].text] else {
            return nil
        }
        var depth = 1
        for index in (open + 1)..<tokens.count {
            if tokens[index].text == tokens[open].text { depth += 1 }
            if tokens[index].text == closing { depth -= 1 }
            if depth == 0 {
                return index
            }
        }
        return nil
    }

    func report(_ path: String, _ range: AdaScriptSourceRange, _ message: String, uncertain: Bool = false) {
        findings.append(.init(
            category: uncertain ? "contract.unverified" : "contract.violation",
            path: path,
            range: range,
            message: message,
            blocking: !uncertain,
            hint: uncertain ? "Add a guard or provide a statically known value or helper." : "Check the declaration, inputs and return path."
        ))
    }

    func collect(_ input: AdaScriptCompilerSource, mode: AdaScriptContractMode) {
        let path = (try? AdaScriptModulePaths.canonicalSourcePath(input.path)) ?? input.path
        let document = AdaScriptSyntaxParser(source: input.source, path: path).parse()
        documents[path] = document
        let tokens = document.tokens
        var claimed = Set<Int>()
        var index = 0
        while index + 1 < tokens.count, tokens[index].text == "@", ["strict", "contracts"].contains(tokens[index + 1].text) {
            if tokens[index + 1].text == "contracts" {
                if !enabled.insert(path).inserted || index + 2 < tokens.count && tokens[index + 2].text == "(" {
                    report(path, tokens[index].range, "Use @contracts once without arguments.")
                }
                claimed.insert(tokens[index].startOffset)
            }
            index += 2
        }
        if mode == .project { enabled.insert(path) }
        for item in document.functions {
            let syntax = item.syntax
            var clauses: [Clause] = []
            for annotation in syntax.annotations where annotation.name != "contracts" && AdaScriptContractReport.annotations.contains(annotation.name) {
                claimed.insert(annotation.offsets.lowerBound)
                guard enabled.contains(path) else {
                    report(path, annotation.range, "Place @contracts before declarations or enable Whole project.")
                    continue
                }
                guard item.bodyRange != nil, !syntax.isAsync, syntax.returnType != nil,
                      syntax.parameters.allSatisfy({ $0.declaredType != nil && $0.name != "result" }),
                      Set(syntax.parameters.map(\.name)).count == syntax.parameters.count else {
                    report(path, annotation.range, "Contracts need a synchronous typed free function with distinct parameter names other than result.")
                    continue
                }
                guard let clause = parse(annotation, syntax, tokens, path) else { continue }
                clauses.append(clause)
                declarations[syntax.name, default: []].append(clause.text)
            }
            guard let body = item.bodyRange else { continue }
            let function = Function(path: path, syntax: syntax, body: body, clauses: clauses)
            functions.append(function)
            symbols[function.key] = function
        }
        for item in document.types.flatMap(\.functions) {
            if let body = item.bodyRange { functions.append(Function(path: path, syntax: item.syntax, body: body, clauses: [])) }
        }
        for pos in tokens.indices where tokens[pos].text == "@" && pos + 1 < tokens.count &&
            AdaScriptContractReport.annotations.contains(tokens[pos + 1].text) && !claimed.contains(tokens[pos].startOffset) {
            report(path, tokens[pos].range, "Misplaced @\(tokens[pos + 1].text). Use @contracts at file start and clauses on typed free functions.")
        }
    }

    private func parse(_ annotation: AdaScriptAnnotationSyntax, _ syntax: AdaScriptFunctionSyntax, _ tokens: [ContractToken], _ path: String) -> Clause? {
        let arguments = tokens.filter { annotation.offsets.contains($0.startOffset) }
        if ["pure", "noAlloc"].contains(annotation.name) {
            guard arguments.count == 2 else {
                report(path, annotation.range, "@\(annotation.name) takes no arguments.")
                return nil
            }
            return Clause(annotation: annotation, expression: .boolean(true), text: "@" + annotation.name)
        }
        var names: [String: AdaScriptType] = [:]
        for parameter in syntax.parameters { names[parameter.name] = parameter.declaredType }
        if annotation.name == "ensures" { names["result"] = syntax.returnType }
        let inner = arguments.dropFirst(3).dropLast()
        let expression = ContractExpr.parse(inner)
        guard arguments.last?.text == ")", expression.type(names) == .bool else {
            report(path, annotation.range, "Invalid @\(annotation.name). Expected a Boolean expression using typed parameters" +
                (annotation.name == "ensures" ? " or result." : "."))
            return nil
        }
        return Clause(annotation: annotation, expression: expression, text: "@\(annotation.name)(\(inner.map(\.text).joined()))")
    }

    func resolve(_ path: String, _ name: String, namespace: String? = nil) -> Function? {
        if namespace == nil, let local = symbols[path + ":" + name] {
            return local
        }
        for item in documents[path]?.syntax.imports ?? [] {
            guard case let .source(target) = try? AdaScriptModulePaths.resolveImport(item.path, from: path) else { continue }
            switch item.kind {
            case let .selected(bindings) where namespace == nil:
                if let binding = bindings.first(where: { $0.localName == name }) {
                    return symbols[target + ":" + binding.name]
                }
            case let .namespace(alias) where alias == namespace:
                return symbols[target + ":" + name]
            default: continue
            }
        }
        return nil
    }
}
