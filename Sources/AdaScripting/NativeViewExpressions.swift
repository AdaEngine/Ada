import AdaScriptCompilerCore
import AdaUI
import Foundation

extension NativeViewSession {
    /// Lower pure expressions to positional operations before layout. No VM objects cross into AdaUI.
    func evaluator(_ expression: Program.Expression, symbols: Symbols) throws -> Evaluate {
        guard !expression.isEmpty, expression.count <= 256 else { throw UIDiagnostic("Invalid UI expression length") }
        var depth = 0
        var split: (index: Int, length: Int, op: String, precedence: Int)?
        var index = 0
        while index < expression.count {
            let item = expression[index].text
            if item == "(" || item == "[" { depth += 1 }
            if item == ")" || item == "]" { depth -= 1 }
            guard depth >= 0 else { throw UIDiagnostic("Unexpected closing delimiter") }
            defer { index += 1 }
            guard depth == 0, index > 0 else { continue }
            let pair = index + 1 < expression.count ? item + expression[index + 1].text : ""
            let length = ["&&", "||", "==", "!=", "<=", ">="].contains(pair) ? 2 : 1
            let operation = length == 2 ? pair : item
            let precedence: Int
            switch operation {
            case "||": precedence = 1
            case "&&": precedence = 2
            case "==", "!=": precedence = 3
            case "<", ">", "<=", ">=": precedence = 4
            case "+", "-":
                if ["!", "-", "+", "*", "/", "%", "<", ">", "=", "&", "|"].contains(expression[index - 1].text) { continue }
                precedence = 5
            case "*", "/", "%": precedence = 6
            default: continue
            }
            if precedence <= (split?.precedence ?? 7) { split = (index, length, operation, precedence) }
            index += length - 1
        }
        guard depth == 0 else { throw UIDiagnostic("Expected closing delimiter") }
        if let split {
            let lhs = try evaluator(Array(expression[..<split.index]), symbols: symbols)
            let rhs = try evaluator(Array(expression.dropFirst(split.index + split.length)), symbols: symbols)
            return try binary(split.op, lhs, rhs)
        }
        let token = expression[0]
        if token.text == "#" {
            let result = try Program.evaluatePredicate(expression, in: environment)
            return { _ in .bool(result) }
        }
        if ["!", "-", "+"].contains(token.text) {
            let operand = try evaluator(Array(expression.dropFirst()), symbols: symbols)
            if token.text == "!" {
                return { try .bool(!Self.boolean(operand($0))) }
            }
            let sign = token.text == "-" ? -1.0 : 1.0
            return { try .number(sign * operand($0).finiteNumber()) }
        }
        if token.text == "(", expression.last?.text == ")" {
            return try evaluator(Array(expression.dropFirst().dropLast()), symbols: symbols)
        }
        if expression.count >= 3, expression[1].text == "(", expression.last?.text == ")" {
            var parameters: [Evaluate] = []
            var start = 2
            for i in 2..<expression.count {
                if depth == 0, expression[i].text == "," || i == expression.count - 1 {
                    parameters.append(try evaluator(Array(expression[start..<i]), symbols: symbols))
                    start = i + 1
                }
                if expression[i].text == "(" { depth += 1 }
                if expression[i].text == ")" { depth -= 1 }
            }
            return try function(token.text, parameters)
        }
        if expression.count == 1 {
            if token.kind == .string {
                let text = try JSONDecoder().decode(String.self, from: Data(token.text.utf8))
                return { _ in .string(text) }
            }
            if let number = Double(token.text), Float(number).isFinite {
                return { _ in .number(number) }
            }
            if let flag = Bool(token.text) {
                return { _ in .bool(flag) }
            }
            if token.text == "null" {
                return { _ in .null }
            }
        }
        if expression.count == 2, token.text == "." {
            let name = expression[1].text
            return { _ in .string(name) }
        }
        guard let slot = symbols.values.lastIndex(of: token.text) else { throw UIDiagnostic("Unknown value '\(token.text)'") }
        var fields: [String] = []
        for i in stride(from: 1, to: expression.count, by: 2) {
            guard expression[i].text == ".", i + 1 < expression.count else { throw UIDiagnostic("Invalid member access") }
            fields.append(expression[i + 1].text)
        }
        return { values in
            guard values.indices.contains(slot) else { throw UIDiagnostic("Missing value") }
            var value = values[slot]
            for key in fields {
                switch value {
                case let .object(object) where object[key] != nil: value = object[key] ?? .null
                case let .array(items) where key == "count": value = .number(Double(items.count))
                case let .string(text) where key == "count": value = .number(Double(text.count))
                default: throw UIDiagnostic("Missing field '\(key)'")
                }
            }
            return value
        }
    }

    private static func boolean(_ value: UIValue) throws -> Bool {
        guard let flag = value.bool else { throw UIDiagnostic("Expected boolean condition") }
        return flag
    }

    private func binary(_ op: String, _ lhs: @escaping Evaluate, _ rhs: @escaping Evaluate) throws -> Evaluate {
        switch op {
        case "&&": return { try .bool(Self.boolean(lhs($0)) && Self.boolean(rhs($0))) }
        case "||": return { try .bool(Self.boolean(lhs($0)) || Self.boolean(rhs($0))) }
        case "==": return { try .bool(lhs($0) == rhs($0)) }
        case "!=": return { try .bool(lhs($0) != rhs($0)) }
        default: break
        }
        let operation: (Double, Double) throws -> UIValue
        switch op {
        case ">": operation = { .bool($0 > $1) }
        case ">=": operation = { .bool($0 >= $1) }
        case "<": operation = { .bool($0 < $1) }
        case "<=": operation = { .bool($0 <= $1) }
        case "+": operation = { .number($0 + $1) }
        case "-": operation = { .number($0 - $1) }
        case "*": operation = { .number($0 * $1) }
        case "/", "%":
            operation = {
                guard $1 != 0 else { throw UIDiagnostic("Invalid operation '\(op)'") }
                return .number(op == "/" ? $0 / $1 : $0.truncatingRemainder(dividingBy: $1))
            }
        default: throw UIDiagnostic("Invalid operation '\(op)'")
        }
        return { values in
            let left = try lhs(values)
            let right = try rhs(values)
            if op == "+", case let .string(first) = left, case let .string(second) = right {
                guard first.utf8.count + second.utf8.count <= 65536 else { throw UIDiagnostic("UI text too long") }
                return .string(first + second)
            }
            let result = try operation(left.finiteNumber(), right.finiteNumber())
            if case let .number(number) = result, !Float(number).isFinite { throw UIDiagnostic("Nonfinite UI expression") }
            return result
        }
    }

    private func function(_ name: String, _ args: [Evaluate]) throws -> Evaluate {
        switch (name, args.count) {
        case ("min", 2): return { try .number(min(args[0]($0).finiteNumber(), args[1]($0).finiteNumber())) }
        case ("max", 2): return { try .number(max(args[0]($0).finiteNumber(), args[1]($0).finiteNumber())) }
        case ("abs", 1): return { try .number(abs(args[0]($0).finiteNumber())) }
        case ("String", 1):
            return { values in
                switch try args[0](values) {
                case let .number(number): return .string(Int(exactly: number).map(String.init) ?? String(number))
                case let .bool(flag): return .string(String(flag))
                case let .string(text): return .string(text)
                default: throw UIDiagnostic("String requires a scalar")
                }
            }
        default: throw UIDiagnostic("Invalid UI expression function '\(name)'")
        }
    }
}
