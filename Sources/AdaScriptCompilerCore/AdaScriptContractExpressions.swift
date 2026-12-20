typealias ContractToken = AdaScriptAnalysisToken

/// Deliberately small expression language. It cannot execute user expressions.
indirect enum ContractExpr: Hashable {
    case integer(Int64)
    case boolean(Bool)
    case name(String)
    case binary(String, Self, Self)
    case unknown

    static func parse(_ tokens: ArraySlice<ContractToken>) -> Self {
        guard !tokens.isEmpty, tokens.count <= 256 else {
            return .unknown
        }
        var reader = Reader(words: tokens.map(\.text))
        let expression = reader.read(0, depth: 0)
        return reader.index == reader.words.count ? expression : .unknown
    }

    private struct Reader {
        static let priority = ["||": 1, "&&": 2, "==": 3, "!=": 3, ">": 4, "<": 4, ">=": 4, "<=": 4, "+": 5, "-": 5]
        let words: [String]
        var index = 0

        mutating func read(_ minimum: Int, depth: Int) -> ContractExpr {
            guard index < words.count, depth < 40 else {
                return .unknown
            }
            let word = words[index]
            index += 1
            var lhs: ContractExpr
            switch word {
            case "(":
                lhs = read(0, depth: depth + 1)
                guard index < words.count, words[index] == ")" else {
                    return .unknown
                }
                index += 1
            case "!": lhs = .binary("==", read(6, depth: depth + 1), .boolean(false))
            case "-": lhs = .binary("-", .integer(0), read(6, depth: depth + 1))
            case "true", "false": lhs = .boolean(word == "true")
            default:
                if let value = Int64(word) {
                    lhs = .integer(value)
                } else if word.first?.isLetter == true || word.first == "_" {
                    lhs = .name(word)
                } else {
                    return .unknown
                }
            }
            while index < words.count {
                var operation = words[index]
                if index + 1 < words.count, Self.priority[operation + words[index + 1]] != nil { operation += words[index + 1] }
                guard let priority = Self.priority[operation], priority >= minimum else { break }
                index += operation.count
                lhs = .binary(operation, lhs, read(priority + 1, depth: depth + 1))
            }
            return lhs
        }
    }

    func type(_ names: [String: AdaScriptType]) -> AdaScriptType? {
        switch self {
        case .boolean: return .bool
        case .integer: return .int
        case .unknown: return nil
        case .name(let key): return names[key]
        case let .binary(op, lhs, rhs):
            guard let first = lhs.type(names), first == rhs.type(names) else {
                return nil
            }
            switch op {
            case "&&", "||": return first == .bool ? .bool : nil
            case "+", "-": return first == .int ? .int : nil
            case "==", "!=": return first == .bool || first == .int ? .bool : nil
            default: return first == .int ? .bool : nil
            }
        }
    }

    func replacing(_ names: [String: Self]) -> Self {
        switch self {
        case let .name(key): return names[key] ?? self
        case let .binary(op, lhs, rhs): return .binary(op, lhs.replacing(names), rhs.replacing(names))
        default: return self
        }
    }

    func mentions(_ key: String) -> Bool {
        switch self {
        case let .name(name): return name == key
        case let .binary(_, lhs, rhs): return lhs.mentions(key) || rhs.mentions(key)
        default: return false
        }
    }
}

/// Bounds are only narrowed by facts true on this path. Arithmetic outside
/// the signed VM integer range is unknown, never evaluated with wrapping.
struct ContractFacts {
    typealias Expr = ContractExpr
    typealias Bounds = ClosedRange<Int64>
    private var limits: [Expr: Bounds] = [:]
    private var truths: [Expr: Bool] = [:]
    private(set) var possible = true

    mutating func bind(_ name: String, to value: Expr) {
        let interval = bounds(value)
        let truth = prove(value)
        limits = limits.filter { !$0.key.mentions(name) }
        truths = truths.filter { !$0.key.mentions(name) }
        limits[.name(name)] = interval
        truths[.name(name)] = truth
    }

    private func bounds(_ value: Expr) -> Bounds? {
        switch value {
        case let .integer(number): return number...number
        case .name: return limits[value] ?? Int64.min...Int64.max
        case let .binary(op, left, right) where op == "+" || op == "-":
            guard let lhs = bounds(left), let rhs = bounds(right) else {
                return nil
            }
            let low = op == "+" ? lhs.lowerBound.addingReportingOverflow(rhs.lowerBound) : lhs.lowerBound.subtractingReportingOverflow(rhs.upperBound)
            let high = op == "+" ? lhs.upperBound.addingReportingOverflow(rhs.upperBound) : lhs.upperBound.subtractingReportingOverflow(rhs.lowerBound)
            guard !low.overflow, !high.overflow else {
                return nil
            }
            let interval = low.partialValue...high.partialValue
            return limits[value].map { interval.clamped(to: $0) } ?? interval
        default: return nil
        }
    }

    private func less(_ lhs: Expr, _ rhs: Expr, equal: Bool) -> Bool? {
        guard let left = bounds(lhs), let right = bounds(rhs) else {
            return nil
        }
        if lhs == rhs {
            return equal
        }
        if equal ? left.upperBound <= right.lowerBound : left.upperBound < right.lowerBound {
            return true
        }
        if equal ? left.lowerBound > right.upperBound : left.lowerBound >= right.upperBound {
            return false
        }
        if case .binary("-", lhs, let term) = rhs, let difference = bounds(term) {
            if difference.lowerBound > 0 {
                return false
            }
            if difference.upperBound < 0 || equal && difference.upperBound == 0 {
                return true
            }
        }
        if case .binary("-", rhs, let term) = lhs, let difference = bounds(term) {
            if difference.lowerBound > 0 || equal && difference.lowerBound == 0 {
                return true
            }
            if difference.upperBound < 0 {
                return false
            }
        }
        return nil
    }

    func prove(_ expression: Expr) -> Bool? {
        if let fact = truths[expression] {
            return fact
        }
        if case let .boolean(value) = expression {
            return value
        }
        guard case let .binary(op, left, right) = expression else {
            return nil
        }
        switch op {
        case "<", "<=": return less(left, right, equal: op == "<=")
        case ">", ">=": return less(right, left, equal: op == ">=")
        case "&&", "||":
            let target = op == "||"
            let lhs = prove(left)
            let rhs = prove(right)
            if lhs == target || rhs == target {
                return target
            }
            return lhs != nil && rhs != nil ? !target : nil
        case "==", "!=":
            if let lhs = prove(left), let rhs = prove(right) {
                return (lhs == rhs) == (op == "==")
            }
            if let lhs = bounds(left), let rhs = bounds(right) {
                if !lhs.overlaps(rhs) {
                    return op == "!="
                }
                if left == right || lhs.lowerBound == lhs.upperBound && lhs == rhs {
                    return op == "=="
                }
            }
            return nil
        default: return nil
        }
    }

    mutating func assume(_ value: Expr, _ truth: Bool = true) {
        guard possible, value != .unknown else {
            return
        }
        if let known = prove(value) {
            possible = known == truth
            return
        }
        truths[value] = truth
        guard case let .binary(op, lhs, rhs) = value else {
            return
        }
        if op == "&&" && truth || op == "||" && !truth {
            assume(lhs, truth)
            assume(rhs, truth)
            return
        }
        guard let left = bounds(lhs), let right = bounds(rhs) else {
            return
        }
        if op == "==" && truth || op == "!=" && !truth {
            limits[lhs] = left.clamped(to: right)
            limits[rhs] = right.clamped(to: left)
            return
        }
        guard ["<", ">", "<=", ">="].contains(op) else {
            return
        }
        let forward = op.hasPrefix("<") == truth
        let small = forward ? lhs : rhs
        let big = forward ? rhs : lhs
        let low = forward ? left : right
        let high = forward ? right : left
        let strict = (op.count == 1) == truth
        let delta: Int64 = strict ? 1 : 0
        guard low.lowerBound < high.upperBound || !strict else {
            possible = false
            return
        }
        limits[small] = low.lowerBound...min(low.upperBound, high.upperBound - delta)
        limits[big] = max(high.lowerBound, low.lowerBound + delta)...high.upperBound
        limits[.binary("-", big, small)] = delta...Int64.max
    }
}
