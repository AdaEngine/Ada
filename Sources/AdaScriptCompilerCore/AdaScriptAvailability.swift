/// Shared semantic checks and lowering for the Gravity VM and native compiler.
/// Conditional compilation and import resolution must precede lowering.
public enum AdaScriptAvailability {
    public static let nativeGlobals = ["__adaOS", "__adaAvailable", "__adaRequireAvailable"]

    public enum Execution: Sendable {
        case interpreted(AdaScriptEnvironment)
        case native
    }

    /// Check a selected module without imposing a type checking or contracts policy.
    public static func diagnostics(
        for sources: [AdaScriptCompilerSource], target: AdaScriptEnvironment
    ) -> [AdaScriptConditionDiagnostic] {
        guard sources.contains(where: { AdaScriptAvailabilityAnalysis.hasAPIConditions($0.source) }) else {
            return []
        }
        let documents = sources.map { AdaScriptSyntaxParser(source: $0.source, path: $0.path).parse() }
        return AdaScriptAvailabilityAnalysis(documents: documents, sources: sources, target: target).diagnostics
    }

    public static func validate(
        _ selection: AdaScriptConditionalCompilation,
        target: AdaScriptEnvironment,
        report: (AdaScriptConditionDiagnostic) -> Void = { _ in }
    ) throws {
        let issues = diagnostics(for: selection.sources, target: target)
        if let error = issues.first(where: { $0.severity == .error }) { throw error }
        selection.warnings.forEach(report)
        issues.forEach(report)
    }

    /// Lower the import-free form. A VM has already reached its device. Ahead-of-time
    /// code must defer the comparison to its host, even for an OS known at build time.
    public static func lower(source: String, path: String, execution: Execution) throws -> String {
        guard AdaScriptAvailabilityAnalysis.hasAPIConditions(source) else {
            return source
        }
        let document = AdaScriptSyntaxParser(source: source, path: path).parse()
        let file = AdaScriptAvailabilityFile(document.includingInterpolations())
        if let issue = file.issues.first { throw issue }
        let outsideStrings = document.expressionTokens.map { _ in
            Set(document.tokens.lazy.filter { $0.text == "#" }.map(\.startOffset))
        }
        let tokens = file.document.tokens
        var edits: [(Range<Int>, String)] = file.attributes.map { ($0, "") }
        for (index, occurrence) in file.predicates {
            let code: String
            let interpolated = outsideStrings?.contains(tokens[index].startOffset) == false
            switch execution {
            case let .interpreted(facts):
                code = boolean(occurrence.value.evaluate(in: facts), interpolated: interpolated)
            case .native:
                guard !interpolated else {
                    throw AdaScriptConditionDiagnostic(path: path, range: tokens[index].range, message: "String interpolation requires the interpreted runtime.")
                }
                switch occurrence.value {
                case let .os(platform):
                    code = "(__adaOS(\"\(platform.rawValue)\"))"
                case let .available(rule):
                    code = "(__adaAvailable(\(nativeArguments(rule))))"
                }
            }
            edits.append((tokens[index].startOffset..<tokens[occurrence.end - 1].endOffset, code))
        }
        // Check entry as well as direct uses. A stored callable or dynamic receiver
        // can outlive the scope that originally obtained it.
        for contract in file.contracts.values {
            guard let body = contract.body, !contract.requirements.isEmpty else { continue }
            let start = tokens[body.lowerBound - 1].endOffset
            var check = ""
            for rule in contract.requirements {
                switch execution {
                case let .interpreted(facts):
                    if !rule.isSatisfied(in: facts) {
                        let message = "\(contract.name) requires \(rule.subject.name) \(rule.minimum) or later"
                        check = " Fiber.abort(\"\(message)\"); return; "
                    }
                case .native:
                    check += " __adaRequireAvailable(\(nativeArguments(rule)), \"\(contract.name)\"); "
                }
            }
            if !check.isEmpty { edits.append((start..<start, check)) }
        }
        return applying(edits, to: source)
    }

    private static func boolean(_ value: Bool, interpolated: Bool) -> String {
        // Gravity replaces the root token of an interpolated expression with
        // its enclosing string. A bare true/false then loses its keyword tag.
        if interpolated {
            return value ? "(1 == 1)" : "(1 == 0)"
        }
        return value ? "(true)" : "(false)"
    }

    private static func nativeArguments(_ rule: AdaScriptRequirement) -> String {
        let version = rule.minimum
        return "\"\(rule.subject.name)\", \(version.major), \(version.minor), \(version.patch)"
    }

    private static func applying(_ edits: [(Range<Int>, String)], to source: String) -> String {
        guard !edits.isEmpty else {
            return source
        }
        let text = Array(source)
        var result = ""
        var start = 0
        for (range, code) in edits.sorted(by: { ($0.0.lowerBound, $0.0.upperBound) < ($1.0.lowerBound, $1.0.upperBound) }) {
            guard range.lowerBound >= start else { continue }
            result.append(contentsOf: text[start..<range.lowerBound])
            result += code
            if !range.isEmpty {
                // Preserve line endings for downstream line-number diagnostics.
                for character in text[range] {
                    if character.isNewline {
                        result.append(character)
                    } else if code.isEmpty {
                        result.append(" ")
                    }
                }
            }
            start = range.upperBound
        }
        result.append(contentsOf: text[start...])
        return result
    }
}

extension AdaScriptEnvironment {
    /// Entry point for the native host. Components arrive as integers from compiled code.
    public func isAvailable(_ subject: String, minimum: AdaScriptVersion) -> Bool {
        guard let subject = AdaScriptRequirement.Subject(subject) else {
            return false
        }
        return AdaScriptRequirement(subject: subject, minimum: minimum).isSatisfied(in: self)
    }
}
