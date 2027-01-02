/// Minimal path-sensitive proofs. No assumption is made about arbitrary Boolean expressions,
/// short-circuit evaluation or code after a conditional return that can fall through.
struct AdaScriptAvailabilityFlow {
    typealias Facts = [AdaScriptRequirement.Subject: AdaScriptVersion]
    private typealias Token = AdaScriptAnalysisToken
    private typealias Region = (range: Range<Int>, facts: Facts)

    private let file: AdaScriptAvailabilityFile
    private let pairs: [Int: Int]
    private var regions: [Region] = []
    private var tokens: [Token] { file.document.tokens }

    init(_ file: AdaScriptAvailabilityFile) {
        self.file = file
        pairs = Self.delimiters(file.document.tokens)
        for contract in file.contracts.values {
            guard let body = contract.body else { continue }
            let facts = Dictionary(contract.requirements.map { ($0.subject, $0.minimum) }, uniquingKeysWith: max)
            record(facts, in: body)
        }
        guard !file.predicates.isEmpty else {
            return
        }
        var ends: [Int] = []
        for i in tokens.indices {
            if tokens[i].text == "{", let end = pairs[i] { ends.append(end) }
            if ends.last == i { ends.removeLast() }
            if tokens[i].text == "if" { analyzeIf(at: i, end: ends.last ?? tokens.count) }
        }
    }

    func facts(at index: Int) -> Facts {
        var result: Facts = [:]
        for region in regions where region.range.contains(index) {
            result.merge(region.facts, uniquingKeysWith: max)
        }
        return result
    }

    private mutating func record(_ facts: Facts, in range: Range<Int>) {
        if !facts.isEmpty, !range.isEmpty { regions.append((range, facts)) }
    }

    private typealias Statement = (content: Range<Int>, next: Int)

    private func test(at index: Int, end: Int) -> (condition: Range<Int>, body: Int)? {
        let start = index + 1
        guard start < end else {
            return nil
        }
        if let predicate = file.predicates[start] {
            return (start..<predicate.end, predicate.end)
        }
        guard tokens[start].text == "(", let close = pairs[start], close < end else {
            return nil
        }
        return ((start + 1)..<close, close + 1)
    }

    private mutating func analyzeIf(at index: Int, end: Int) {
        guard let (condition, body) = test(at: index, end: end), condition.count <= 256,
              let branch = statement(at: body, end: end) else {
            return
        }
        let whenTrue = proofs(condition, positive: true)
        let whenFalse = proofs(condition, positive: false)
        guard !whenTrue.isEmpty || !whenFalse.isEmpty else {
            return
        }
        record(whenTrue, in: branch.content)
        var after = branch.next
        var exitsOnFalse = false
        if after < end, tokens[after].text == "else" {
            guard let alternative = statement(at: after + 1, end: end) else {
                return
            }
            record(whenFalse, in: alternative.content)
            exitsOnFalse = returns(in: alternative.content)
            after = alternative.next
        }
        // A single-statement parent may skip this entire conditional. A switch
        // may also enter the block directly at a subsequent case label.
        guard after < end, index == 0 || ["{", "}", ";"].contains(tokens[index - 1].text) else {
            return
        }
        let exitsOnTrue = returns(in: branch.content)
        guard exitsOnTrue != exitsOnFalse else {
            return
        }
        let scope = (after..<end).first { tokens[$0].text == "case" || tokens[$0].text == "default" } ?? end
        record(exitsOnTrue ? whenFalse : whenTrue, in: after..<scope)
    }

    /// Only a return at this block's own statement boundary excludes fallthrough.
    /// Skip nested blocks and arguments, which may contain a conditional return.
    private func returns(in range: Range<Int>) -> Bool {
        var index = range.lowerBound
        while index < range.upperBound {
            if tokens[index].text == "return",
               index == range.lowerBound || [";", "}"].contains(tokens[index - 1].text) {
                return true
            }
            index = (pairs[index] ?? index) + 1
        }
        return false
    }

    private func statement(at start: Int, end: Int, depth: Int = 0) -> Statement? {
        guard start < end, depth < 32 else {
            return nil
        }
        if tokens[start].text == "{" {
            guard let close = pairs[start], close < end else {
                return nil
            }
            return ((start + 1)..<close, close + 1)
        }
        if tokens[start].text == "if" {
            guard let (_, body) = test(at: start, end: end),
                  let branch = statement(at: body, end: end, depth: depth + 1) else {
                return nil
            }
            var next = branch.next
            if next < end, tokens[next].text == "else" {
                guard let alternative = statement(at: next + 1, end: end, depth: depth + 1) else {
                    return nil
                }
                next = alternative.next
            }
            return (start..<next, next)
        }
        var index = start
        while index < end {
            if tokens[index].text == ";" {
                return (start..<index, index + 1)
            }
            guard !["{", "}", "else"].contains(tokens[index].text) else {
                return nil
            }
            index = (pairs[index] ?? index) + 1
        }
        return nil
    }

    /// Intersect alternative paths and combine simultaneous facts. A weaker minimum is
    /// the only guarantee shared by two alternatives checking different versions.
    private func proofs(_ range: Range<Int>, positive: Bool, depth: Int = 0) -> Facts {
        guard !range.isEmpty, depth < 32 else {
            return [:]
        }
        // Gravity accepts word and symbolic operators in the same expression.
        for (symbol, word) in [("|", "or"), ("&", "and")] {
            var index = range.lowerBound
            var start = index
            var result: Facts?
            while index < range.upperBound {
                // A top-level conditional can bypass a Boolean operand in either arm.
                if tokens[index].text == "?" {
                    return [:]
                }
                let paired = tokens[index].text == symbol && index + 1 < range.upperBound && tokens[index + 1].text == symbol
                if paired || tokens[index].text == word {
                    let part = proofs(start..<index, positive: positive, depth: depth + 1)
                    result = combine(result, part, intersect: (symbol == "|") == positive)
                    index += paired ? 2 : 1
                    start = index
                } else {
                    index = (pairs[index] ?? index) + 1
                }
            }
            if let result {
                let part = proofs(start..<range.upperBound, positive: positive, depth: depth + 1)
                return combine(result, part, intersect: (symbol == "|") == positive)
            }
        }
        let start = range.lowerBound
        if tokens[start].text == "(", pairs[start] == range.upperBound - 1 {
            return proofs((start + 1)..<(range.upperBound - 1), positive: positive, depth: depth + 1)
        }
        if tokens[start].text == "!" || tokens[start].text == "not" {
            return proofs((start + 1)..<range.upperBound, positive: !positive, depth: depth + 1)
        }
        guard positive, let test = file.predicates[start], test.end == range.upperBound,
              case let .available(rule) = test.value else { return [:] }
        return [rule.subject: rule.minimum]
    }

    private func combine(_ first: Facts?, _ second: Facts, intersect: Bool) -> Facts {
        guard let first else {
            return second
        }
        if !intersect {
            return first.merging(second, uniquingKeysWith: max)
        }
        var result: Facts = [:]
        for (key, minimum) in first {
            if let other = second[key] { result[key] = min(minimum, other) }
        }
        return result
    }

    private static func delimiters(_ tokens: [Token]) -> [Int: Int] {
        let opening = [")": "(", "}": "{", "]": "["]
        var stack: [Int] = []
        var result: [Int: Int] = [:]
        for i in tokens.indices where tokens[i].kind == .punctuation {
            if let expected = opening[tokens[i].text] {
                guard let start = stack.popLast(), tokens[start].text == expected else {
                    return [:]
                }
                result[start] = i
            } else if ["(", "{", "["].contains(tokens[i].text) {
                stack.append(i)
            }
        }
        return stack.isEmpty ? result : [:]
    }
}
