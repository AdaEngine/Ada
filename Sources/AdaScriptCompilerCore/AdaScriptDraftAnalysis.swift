/// Static facts about one immutable source set. No VM or host callbacks are entered.
public struct AdaScriptDraftAnalysis: Sendable {
    public struct Finding: Sendable, Hashable {
        public let category: String
        public let path: String?
        public let range: AdaScriptSourceRange?
        public let message: String
        public let blocking: Bool
        public let hint: String
    }

    public let contracts: AdaScriptContractReport
    public let metadata: AdaScriptSchemaParser.RuntimeMetadata?
    public let findings: [Finding]
    public let functions: [AdaScriptFunctionSyntax]
    private let files: [String: FileCheck]

    private struct FileCheck: Sendable {
        let source: String
        let issues: [Finding]
    }

    /// Reuse only file-local results. Imports, schema dependencies and types are module-wide.
    @concurrent public static func analyze(
        sources: [AdaScriptCompilerSource],
        mode: AdaScriptTypeCheckingMode,
        contracts: AdaScriptContractMode = .auto,
        previous: Self? = nil,
        parallel: Bool = true,
        context: AdaScriptBuildContext = .init()
    ) async throws -> Self {
        try Task.checkCancellation()
        let selection = try AdaScriptConditionalCompilation(sources: sources.sorted { $0.path < $1.path }, context: context)
        let ordered = selection.sources
        let graph = try AdaScriptModuleGraph(selection: selection)
        let checks = try await fileChecks(ordered, previous: previous, parallel: parallel)
        return try finish(selection, mode, contracts, graph, checks, context)
    }

    /// The browser's isolated compiler bridge has no asynchronous host callbacks.
    public static func analyzeSerial(
        sources: [AdaScriptCompilerSource],
        mode: AdaScriptTypeCheckingMode,
        contracts: AdaScriptContractMode = .auto,
        context: AdaScriptBuildContext = .init()
    ) throws -> Self {
        let selection = try AdaScriptConditionalCompilation(sources: sources.sorted { $0.path < $1.path }, context: context)
        let graph = try AdaScriptModuleGraph(selection: selection)
        var checks: [String: FileCheck] = [:]
        for input in selection.sources { checks[input.path] = check(input) }
        return try finish(selection, mode, contracts, graph, checks, context)
    }

    private static func finish(
        _ selection: AdaScriptConditionalCompilation,
        _ mode: AdaScriptTypeCheckingMode,
        _ contracts: AdaScriptContractMode,
        _ graph: AdaScriptModuleGraph,
        _ checks: [String: FileCheck],
        _ context: AdaScriptBuildContext
    ) throws -> Self {
        let ordered = selection.sources
        var issues = selection.warnings.map(\.finding) + ordered.flatMap { checks[$0.path]?.issues ?? [] }
        if ordered.isEmpty {
            issues.append(Finding(category: "sources", path: nil, range: nil, message: "No AdaScript sources.", blocking: true, hint: "Add a source under the configured root."))
        }
        var edges: [String: [String]] = [:]
        for path in graph.sortedPaths {
            guard let tree = graph.modules[path]?.tree else { continue }
            for diagnostic in tree.importDiagnostics {
                issues.append(importProblem(path, diagnostic.range, diagnostic.message))
            }
            for item in tree.imports {
                do {
                    if case let .source(target) = try AdaScriptModulePaths.resolveImport(item.path, from: path) {
                        if graph.modules[target] == nil {
                            issues.append(importProblem(path, item.pathRange, "Cannot resolve import: \(item.path)"))
                        } else {
                            edges[path, default: []].append(target)
                        }
                    }
                } catch {
                    issues.append(importProblem(path, item.pathRange, String(describing: error)))
                }
            }
        }
        for cycle in AdaScriptModuleOrdering.cycles(edges: edges) {
            issues.append(importProblem(cycle.first, nil, "Import cycle: " + cycle.joined(separator: " -> ")))
        }
        for issue in graph.semanticDiagnostics() {
            issues.append(importProblem(issue.path, issue.range, issue.message))
        }
        try Task.checkCancellation()
        var environment = AdaScriptTypeEnvironment.standard
        var metadata: AdaScriptSchemaParser.RuntimeMetadata?
        do {
            let facts = try AdaScriptSchemaParser.runtimeMetadata(sources: ordered)
            environment.register(schemas: facts.schemas)
            metadata = facts
        } catch {
            var path: String?
            if case let AdaScriptSchemaError.invalid(source, _) = error { path = source }
            issues.append(Finding(
                category: "schema",
                path: path,
                range: nil,
                message: String(describing: error),
                blocking: true,
                hint: "Check declarations, stable IDs, aliases and defaults across the module."
            ))
        }
        let analysis = AdaScriptAnalyzer.analyze(sources: ordered, environment: environment, context: context)
        issues += analysis.conditionDiagnostics.map(\.finding)
        for file in analysis.sources {
            for issue in file.typeIssues {
                issues.append(Finding(
                    category: "type.\(issue.kind)",
                    path: issue.path,
                    range: issue.range,
                    message: issue.message,
                    blocking: mode == .strict || file.syntax.isStrict,
                    hint: "Check the declared type and the supplied value."
                ))
            }
        }
        try Task.checkCancellation()
        let report = AdaScriptContractReport.analyze(sources: ordered, mode: contracts)
        issues += report.findings
        return Self(contracts: report, metadata: metadata, findings: issues, functions: analysis.sources.flatMap(\.syntax.functions), files: checks)
    }

    private static func importProblem(_ path: String?, _ range: AdaScriptSourceRange?, _ message: String) -> Finding {
        Finding(category: "import", path: path, range: range, message: message, blocking: true, hint: "Check the relative path and exported names.")
    }

    private static func fileChecks(
        _ sources: [AdaScriptCompilerSource], previous: Self?, parallel: Bool
    ) async throws -> [String: FileCheck] {
        var result: [String: FileCheck] = [:]
        var pending: [AdaScriptCompilerSource] = []
        for source in sources {
            if let cached = previous?.files[source.path], cached.source.utf8.elementsEqual(source.source.utf8) {
                result[source.path] = cached
            } else {
                pending.append(source)
            }
        }
        if !parallel || pending.count < 2 {
            for source in pending {
                try Task.checkCancellation()
                result[source.path] = check(source)
            }
        } else {
            try await withThrowingTaskGroup(of: (String, FileCheck).self) { group in
                for (index, source) in pending.enumerated() {
                    try Task.checkCancellation()
                    if index >= 4, let (path, checked) = try await group.next() { result[path] = checked }
                    group.addTask { (source.path, check(source)) }
                }
                for try await (path, checked) in group { result[path] = checked }
            }
        }
        return result
    }

    private static func check(_ input: AdaScriptCompilerSource) -> FileCheck {
        var issues = AdaScriptLinter.lint(source: input.source).map {
            Finding(
                category: "lint.\($0.rule.rawValue)",
                path: input.path,
                range: $0.range,
                message: $0.rule.message,
                blocking: false,
                hint: $0.rule.message
            )
        }
        // The editor parser tolerates incomplete input. Catch unmatched delimiters before reporting facts.
        var lexer = AdaScriptAnalysisLexer(source: input.source)
        var stack: [AdaScriptAnalysisToken] = []
        let pairs = [")": "(", "]": "[", "}": "{"]
        let tokens = lexer.lex()
        if tokens.isEmpty || lexer.incompleteToken != nil {
            issues.append(Finding(
                category: "syntax",
                path: input.path,
                range: lexer.incompleteToken,
                message: tokens.isEmpty ? "Empty source." : "Unterminated string or block comment.",
                blocking: !tokens.isEmpty,
                hint: tokens.isEmpty ? "Confirm this file is intentionally empty." : "Close the string or comment before checking again."
            ))
        }
        for token in tokens where token.kind == .punctuation {
            if let expected = pairs[token.text] {
                if stack.last?.text == expected {
                    stack.removeLast()
                } else {
                    stack.append(token)
                    break
                }
            } else if pairs.values.contains(token.text) {
                stack.append(token)
            }
        }
        if let token = stack.last {
            issues.append(Finding(
                category: "syntax",
                path: input.path,
                range: token.range,
                message: "Unmatched delimiter '\(token.text)'.",
                blocking: true,
                hint: "Balance opening and closing delimiters."
            ))
        }
        return FileCheck(source: input.source, issues: issues)
    }
}
