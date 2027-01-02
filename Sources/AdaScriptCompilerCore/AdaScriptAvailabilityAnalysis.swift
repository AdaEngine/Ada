import Foundation

/// A contract belongs to a declaration location. Spelling alone cannot identify an API.
struct AdaScriptCallableContract {
    typealias Use = AdaScriptReferenceIndex.Location

    let name: String
    let body: Range<Int>?
    var requirements: [AdaScriptRequirement] = []
    var deprecation: String?

    func check(at use: Use, target: AdaScriptEnvironment?, proofs: AdaScriptAvailabilityFlow.Facts) -> [AdaScriptConditionDiagnostic] {
        var issues: [AdaScriptConditionDiagnostic] = []
        for rule in requirements {
            // A portable game cannot run Studio APIs. Only the receiver can check OS and engine versions.
            if let target {
                if rule.isSatisfied(in: target) { continue }
            } else if rule.subject != .studio {
                continue
            }
            if let minimum = proofs[rule.subject], minimum >= rule.minimum { continue }
            issues.append(.init(
                path: use.path,
                range: use.range,
                message: "'\(name)' requires \(rule.subject.name) \(rule.minimum) or later. Guard this use with if \(rule.guardText)."
            ))
        }
        if let deprecation {
            issues.append(.init(path: use.path, range: use.range, message: deprecation, severity: .warning))
        }
        return issues
    }
}

/// Source offsets are retained for lowering. Token positions are used to prove control flow.
struct AdaScriptAvailabilityFile {
    struct Predicate {
        let value: AdaScriptPredicate
        let end: Int
    }

    private typealias Token = AdaScriptAnalysisToken
    private typealias Issue = AdaScriptConditionDiagnostic
    private typealias Location = AdaScriptReferenceIndex.Location

    let document: AdaScriptParsedDocument
    let positions: [AdaScriptSourcePosition: Int]
    private(set) var issues: [AdaScriptConditionDiagnostic] = []
    private(set) var predicates: [Int: Predicate] = [:]
    private(set) var contracts: [AdaScriptReferenceIndex.Location: AdaScriptCallableContract] = [:]
    private(set) var attributes: [Range<Int>] = []

    init(_ document: AdaScriptParsedDocument) {
        self.document = document
        let tokens = document.tokens
        positions = Dictionary(uniqueKeysWithValues: tokens.indices.map { (tokens[$0].range.start, $0) })
        for index in tokens.indices where tokens[index].text == "#" && index + 1 < tokens.count {
            guard ["os", "available"].contains(tokens[index + 1].text), tokens[index].endOffset == tokens[index + 1].startOffset else {
                continue
            }
            var reader = AdaScriptConditionParser(
                path: document.syntax.path, origin: tokens[index].range, tokens: tokens[(index + 1)...]
            )
            do {
                let predicate = try reader.predicate()
                predicates[index] = Predicate(value: predicate, end: reader.tokens.startIndex)
            } catch {
                issues.append(error)
            }
        }
        let annotated = document.syntax.annotations.filter(Self.isAPIAttribute)
        guard !annotated.isEmpty else {
            return
        }
        var remaining = Set(annotated.map(\.offsets))
        for function in document.functions + document.types.flatMap(\.functions) {
            let annotations = function.syntax.annotations.filter(Self.isAPIAttribute)
            guard !annotations.isEmpty, let index = positions[function.syntax.range.start], index + 1 < tokens.count else { continue }
            var contract = AdaScriptCallableContract(name: function.syntax.name, body: function.bodyRange)
            for annotation in annotations {
                remaining.remove(annotation.offsets)
                attributes.append(annotation.offsets)
                do {
                    try read(annotation, into: &contract)
                } catch {
                    issues.append(error)
                }
            }
            let key = Location(path: document.syntax.path, range: tokens[index + 1].range)
            contracts[key] = contract
        }
        for item in annotated where remaining.contains(item.offsets) {
            issues.append(.init(
                path: document.syntax.path,
                range: item.range,
                message: "@\(item.name) can only annotate a function or method."
            ))
        }
    }

    private static func isAPIAttribute(_ item: AdaScriptAnnotationSyntax) -> Bool {
        item.name == "available" || item.name == "deprecated"
    }

    private func read(_ item: AdaScriptAnnotationSyntax, into contract: inout AdaScriptCallableContract) throws(Issue) {
        func failure(_ text: String) -> Issue { .init(path: document.syntax.path, range: item.range, message: text) }
        guard let index = positions[item.range.start] else {
            return
        }
        if item.name == "available" {
            var reader = AdaScriptConditionParser(
                path: document.syntax.path, origin: item.range, tokens: document.tokens[(index + 1)...]
            )
            let predicate: AdaScriptPredicate
            do {
                predicate = try reader.predicate()
            } catch {
                throw failure("Invalid @available. " + error.message)
            }
            guard case let .available(rule) = predicate else { throw failure("Expected @available(subject, version, *)") }
            guard !contract.requirements.contains(where: { $0.subject == rule.subject }) else {
                throw failure("Duplicate @available requirement for \(rule.subject.name).")
            }
            contract.requirements.append(rule)
            return
        }

        guard contract.deprecation == nil else { throw failure("Duplicate @deprecated attribute.") }
        if let problem = item.problem { throw failure(problem) }
        let tokens = document.tokens
        let hasArguments = index + 2 < tokens.count && tokens[index + 2].text == "("
        if hasArguments, item.values.isEmpty { throw failure("Use @deprecated or supply message: or renamed:.") }
        var arguments: [String: String] = [:]
        for pair in item.values {
            guard let label = pair.label, ["message", "renamed"].contains(label),
                  case let .string(value) = pair.value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw failure("@deprecated accepts nonempty message: and renamed: strings.")
            }
            guard arguments.updateValue(value, forKey: label) == nil else {
                throw failure("Duplicate @deprecated argument '\(label)'.")
            }
        }
        var text = "'\(contract.name)' is deprecated."
        if let message = arguments["message"] { text += " " + message }
        if let name = arguments["renamed"] { text += " Renamed to '\(name)'." }
        contract.deprecation = text
    }
}

struct AdaScriptAvailabilityAnalysis {
    typealias Location = AdaScriptReferenceIndex.Location
    typealias Contract = AdaScriptCallableContract
    private(set) var diagnostics: [AdaScriptConditionDiagnostic] = []

    init(documents: [AdaScriptParsedDocument], sources: [AdaScriptCompilerSource], target: AdaScriptEnvironment?) {
        guard sources.contains(where: { Self.hasAPIConditions($0.source) }) else {
            return
        }
        let expressions = documents.map { $0.includingInterpolations() }
        let files = expressions.map(AdaScriptAvailabilityFile.init)
        diagnostics = files.flatMap(\.issues)
        for document in expressions {
            for token in document.tokens where token.kind == .identifier && AdaScriptAvailability.nativeGlobals.contains(token.text) {
                diagnostics.append(.init(path: document.syntax.path, range: token.range, message: "'\(token.text)' is reserved for availability checks."))
            }
        }
        guard files.contains(where: { !$0.contracts.isEmpty }) else {
            return
        }

        let index = AdaScriptReferenceIndex(documents: expressions)
        var uses: [String: [Location: Contract]] = [:]
        for file in files where !file.contracts.isEmpty {
            for declaration in index.declarations(in: file.document.syntax.path) ?? [] {
                guard let contract = file.contracts[declaration.location] else { continue }
                for reference in declaration.references {
                    uses[reference.path, default: [:]][reference] = contract
                }
            }
        }
        for file in files {
            guard let references = uses[file.document.syntax.path] else { continue }
            let flow = AdaScriptAvailabilityFlow(file)
            for (use, contract) in references {
                guard let index = file.positions[use.range.start] else { continue }
                diagnostics += contract.check(at: use, target: target, proofs: flow.facts(at: index))
            }
        }
        diagnostics.sort { lhs, rhs in
            if lhs.path != rhs.path {
                return lhs.path < rhs.path
            }
            if lhs.range.start.line != rhs.range.start.line {
                return lhs.range.start.line < rhs.range.start.line
            }
            if lhs.range.start.utf16Column != rhs.range.start.utf16Column {
                return lhs.range.start.utf16Column < rhs.range.start.utf16Column
            }
            return lhs.severity == .error && rhs.severity == .warning
        }
    }

    static func hasAPIConditions(_ text: String) -> Bool {
        text.contains("#os") || text.contains("#available") || (text.contains("@") && (text.contains("available") || text.contains("deprecated")))
    }
}
