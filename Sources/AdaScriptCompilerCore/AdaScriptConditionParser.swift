enum AdaScriptPredicate: Hashable, Sendable {
    case os(AdaScriptPlatform)
    case available(AdaScriptRequirement)

    func evaluate(in facts: AdaScriptEnvironment) -> Bool {
        switch self {
        case let .os(platform): facts.platform == platform
        case let .available(requirement): requirement.isSatisfied(in: facts)
        }
    }
}

/// The directive parser and the two runtime spellings share a token grammar. Parse both
/// operands even when the first one determines the result, including in an inactive group.
struct AdaScriptConditionParser {
    typealias Issue = AdaScriptConditionDiagnostic
    typealias Token = AdaScriptAnalysisToken

    /// A portable transfer can resolve flags and the absence of Studio. Its receiving player
    /// must supply the platform, deployment floor and engine. Keep only the undecided tests.
    enum Outcome: Equatable {
        case value(Bool)
        case deferred(String)

        var negated: Self {
            switch self {
            case let .value(value): .value(!value)
            case let .deferred(text): .deferred("!" + text)
            }
        }

        var grouped: Self {
            if case let .deferred(text) = self {
                return .deferred("(" + text + ")")
            }
            return self
        }

        func combining(_ rhs: Self, conjunction: Bool) -> Self {
            switch (self, rhs) {
            case let (.value(lhs), _): lhs == conjunction ? rhs : self
            case let (_, .value(value)): value == conjunction ? self : rhs
            case let (.deferred(lhs), .deferred(rhs)): .deferred(lhs + (conjunction ? " && " : " || ") + rhs)
            }
        }
    }

    let path: String
    private let portable: Bool
    let origin: AdaScriptSourceRange
    var tokens: ArraySlice<Token>
    private(set) var warnings: [Issue] = []
    private(set) var usesPlatform = false

    init(path: String, origin: AdaScriptSourceRange, tokens: ArraySlice<Token>, portable: Bool = false) {
        self.path = path
        self.portable = portable
        self.origin = origin
        self.tokens = tokens
    }

    /// Predicate names and subjects are syntax. Ordinary declarations named os or available
    /// still resolve through the surrounding scope.
    static func isConditionName(at index: Int, in tokens: [Token]) -> Bool {
        let name = index >= 2 && tokens[index - 1].text == "(" ? index - 2 : index
        guard name > 0 else {
            return false
        }
        switch tokens[name - 1].text {
        case "#": return tokens[name].text == "os" || tokens[name].text == "available"
        case "@": return tokens[name].text == "available" || tokens[name].text == "deprecated"
        default: return false
        }
    }

    mutating func condition(in context: AdaScriptBuildContext) throws(Issue) -> Outcome {
        guard tokens.count <= 256 else { throw error("Compilation condition exceeds 256 tokens") }
        let value = try expression(context, depth: 0)
        try requireEnd()
        return value
    }

    mutating func predicate() throws(Issue) -> AdaScriptPredicate {
        guard let token = tokens.first, token.text == "os" || token.text == "available" else {
            throw error("Expected 'os' or 'available'")
        }
        tokens.removeFirst()
        try require("(")
        guard let subject = tokens.first else { throw error("Expected a platform or product name") }
        let result: AdaScriptPredicate
        if token.text == "os" {
            guard let platform = AdaScriptPlatform(rawValue: subject.text) else {
                throw error("Unknown operating system '\(subject.text)'")
            }
            result = .os(platform)
            tokens.removeFirst()
        } else {
            guard let name = AdaScriptRequirement.Subject(subject.text) else {
                throw error("Unsupported version subject '\(subject.text)'")
            }
            tokens.removeFirst()
            try require(",")
            guard let number = tokens.first, number.kind == .number, let version = AdaScriptVersion(number.text) else {
                throw error("Expected a version with one to three unsigned decimal components")
            }
            tokens.removeFirst()
            try require(",")
            try require("*")
            result = .available(.init(subject: name, minimum: version))
        }
        try require(")")
        return result
    }

    func requireEnd() throws(Issue) {
        guard tokens.isEmpty else { throw error("Unexpected token in compilation directive") }
    }

    private mutating func expression(_ context: AdaScriptBuildContext, depth: Int) throws(Issue) -> Outcome {
        var result = try conjunction(context, depth: depth)
        while try consumeOperator("|") {
            let rhs = try conjunction(context, depth: depth)
            result = result.combining(rhs, conjunction: false)
        }
        return result
    }

    private mutating func conjunction(_ context: AdaScriptBuildContext, depth: Int) throws(Issue) -> Outcome {
        var result = try unary(context, depth: depth)
        while try consumeOperator("&") {
            let rhs = try unary(context, depth: depth)
            result = result.combining(rhs, conjunction: true)
        }
        return result
    }

    private mutating func unary(_ context: AdaScriptBuildContext, depth: Int) throws(Issue) -> Outcome {
        guard depth < 32 else { throw error("Compilation condition exceeds 32 levels") }
        if consume("!") {
            return try unary(context, depth: depth + 1).negated
        }
        if consume("(") {
            let result = try expression(context, depth: depth + 1)
            try require(")")
            return result.grouped
        }
        guard let token = tokens.first, token.kind == .identifier, AdaScriptBuildContext.isFlag(token.text) else {
            throw error("Expected a flag, os(...) or available(...)")
        }
        if token.text == "os" || token.text == "available" {
            let input = tokens
            let test = try predicate()
            switch test {
            case .os: usesPlatform = true
            case let .available(rule):
                usesPlatform = usesPlatform || rule.subject.isPlatform
            }
            if portable {
                if case let .available(rule) = test, rule.subject == .studio {
                    return .value(false)
                }
                return .deferred(input[..<tokens.startIndex].map(\.text).joined())
            }
            if case let .available(requirement) = test, requirement.missingVersion(in: context.target) {
                warnings.append(.init(
                    path: path,
                    range: token.range,
                    message: "Unknown \(requirement.subject.name) version. This check evaluates to false.",
                    severity: .warning
                ))
            }
            return .value(test.evaluate(in: context.target))
        }
        tokens.removeFirst()
        return .value(context.contains(token.text))
    }

    private mutating func consumeOperator(_ symbol: String) throws(Issue) -> Bool {
        guard let first = tokens.first, consume(symbol) else {
            return false
        }
        guard tokens.first?.startOffset == first.endOffset, consume(symbol) else {
            throw error("Expected '\(symbol)\(symbol)'")
        }
        return true
    }

    private mutating func require(_ symbol: String) throws(Issue) {
        guard consume(symbol) else { throw error("Expected '\(symbol)'") }
    }

    private mutating func consume(_ symbol: String) -> Bool {
        guard tokens.first?.text == symbol else {
            return false
        }
        tokens.removeFirst()
        return true
    }

    private func error(_ message: String) -> Issue {
        Issue(path: path, range: tokens.first?.range ?? origin, message: message)
    }
}
