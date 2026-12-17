/// Consumes the language parser's computed-body token range. Never rewrites source.
struct ViewInstructionParser {
    typealias Program = AdaScriptViewProgram
    let path: String
    let tokens: [AdaScriptAnalysisToken]
    var cursor: Int
    let end: Int

    private var current: String? { cursor < end ? tokens[cursor].text : nil }

    func error(_ message: String) -> AdaScriptViewBuilderError {
        .init(path: path, line: tokens[min(cursor, end)].range.start.line + 1, message: message)
    }

    private mutating func take(_ text: String) -> Bool {
        guard current == text else {
            return false
        }
        cursor += 1
        return true
    }

    private mutating func require(_ text: String) throws {
        guard take(text) else { throw error("Expected '\(text)'") }
    }

    private mutating func identifier() throws -> AdaScriptAnalysisToken {
        guard cursor < end, tokens[cursor].kind == .identifier else { throw error("Expected identifier") }
        defer { cursor += 1 }
        return tokens[cursor]
    }

    private mutating func expression(until stops: Set<String>, singleLine: Bool = false) throws -> Program.Expression {
        let start = cursor
        var closing: [String] = []
        while let text = current {
            if closing.isEmpty {
                if stops.contains(text) { break }
                if singleLine, cursor > start, tokens[cursor].range.start.line > tokens[cursor - 1].range.end.line { break }
            }
            switch text {
            case "(": closing.append(")")
            case "[": closing.append("]")
            case "{": closing.append("}")
            case ")", "]", "}":
                guard closing.popLast() == text else { throw error("Mismatched delimiter") }
            default: break
            }
            cursor += 1
        }
        guard closing.isEmpty, start < cursor else { throw error("Expected complete expression") }
        return Array(tokens[start..<cursor])
    }

    mutating func instructions(depth: Int) throws -> [Program.Instruction] {
        guard depth < Program.maximumDepth else { throw error("View nesting limit exceeded") }
        var result: [Program.Instruction] = []
        while cursor < end, current != "}" {
            if take(";") { continue }
            if take("if") {
                result.append(try branch(depth: depth))
            } else if take("for") {
                let name = try identifier().text
                try require("in")
                let collection = try expression(until: ["{"])
                result.append(.loop(name, collection: collection, body: try group(depth: depth)))
            } else if take("let") || take("var") {
                let name = try identifier().text
                try require("=")
                result.append(.local(name, try expression(until: [";", "}"], singleLine: true)))
            } else {
                let start = cursor
                let call = try invocation(depth: depth)
                var modifiers: [Program.Call] = []
                while take(".") { modifiers.append(try invocation(depth: depth)) }
                if current == "=", call.isReference, modifiers.allSatisfy(\.isReference) {
                    let target = Array(tokens[start..<cursor])
                    cursor += 1
                    result.append(.assignment(target, try expression(until: [";", "}"], singleLine: true)))
                } else {
                    result.append(.call(call, modifiers: modifiers))
                }
            }
        }
        return result
    }

    private mutating func group(depth: Int) throws -> [Program.Instruction] {
        try require("{")
        let children = try instructions(depth: depth + 1)
        try require("}")
        return children
    }

    private mutating func branch(depth: Int) throws -> Program.Instruction {
        guard depth < Program.maximumDepth else { throw error("Conditional nesting limit exceeded") }
        let condition = try expression(until: ["{"])
        let first = try group(depth: depth)
        var second: [Program.Instruction] = []
        if take("else") {
            if take("if") {
                second = [try branch(depth: depth + 1)]
            } else {
                second = try group(depth: depth)
            }
        }
        return .branch(condition, then: first, otherwise: second)
    }

    private mutating func invocation(depth: Int) throws -> Program.Call {
        let name = try identifier()
        let isReference = current != "(" && current != "{"
        var arguments: [Program.Argument] = []
        var labels = Set<String>()
        if take("("), !take(")") {
            repeat {
                var label: String?
                if cursor + 1 < end, tokens[cursor + 1].text == ":" {
                    let key = try identifier().text
                    guard labels.insert(key).inserted else { throw error("Duplicate argument '\(key)'") }
                    label = key
                    cursor += 1
                }
                arguments.append(.init(label: label, value: try expression(until: [",", ")"])))
            } while take(",") && current != ")"
            try require(")")
        }
        var blocks: [Program.Block] = []
        var label: String?
        while take("{") {
            let parameters = try blockParameters()
            let children = try instructions(depth: depth + 1)
            try require("}")
            blocks.append(.init(label: label, parameters: parameters, instructions: children))
            guard cursor + 2 < end, tokens[cursor + 1].text == ":", tokens[cursor + 2].text == "{" else { break }
            let key = try identifier().text
            guard labels.insert(key).inserted else { throw error("Duplicate builder '\(key)'") }
            label = key
            cursor += 1
        }
        return .init(symbol: name, isReference: isReference, arguments: arguments, blocks: blocks)
    }

    private mutating func blockParameters() throws -> [String] {
        let start = cursor
        var names: [String] = []
        while cursor < end, tokens[cursor].kind == .identifier {
            names.append(try identifier().text)
            if take("in") {
                guard Set(names).count == names.count else { throw error("Duplicate builder parameter") }
                return names
            }
            if !take(",") { break }
        }
        cursor = start
        return []
    }
}
