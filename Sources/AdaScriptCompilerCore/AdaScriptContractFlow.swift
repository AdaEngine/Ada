extension ContractProgram {
    func check() {
        for path in enabled.sorted() {
            guard let document = documents[path] else { continue }
            for binding in document.bindings + document.types.flatMap(\.bindings) {
                guard let range = binding.initializerRange else { continue }
                calls(path, document.tokens, range, ContractFacts())
            }
        }
        for function in functions where enabled.contains(function.path) {
            guard let tokens = documents[function.path]?.tokens else { continue }
            var facts = ContractFacts()
            for clause in function.requirements {
                facts.assume(clause.expression)
                if !facts.possible {
                    report(function.path, clause.annotation.range, "Contradictory entry conditions at \(clause.text).")
                    break
                }
            }
            guard facts.possible else { continue }
            let returns = visit(function, tokens, function.body, &facts, depth: 0)
            if !returns, facts.possible, let clause = function.guarantees.first {
                report(function.path, clause.annotation.range, "Unverified \(clause.text) on a path without a known return.", uncertain: true)
            }
            for effect in function.clauses where ["pure", "noAlloc"].contains(effect.annotation.name) {
                var visited = Set<String>()
                checkEffects(function, effect.annotation.name, &visited, chain: [])
            }
        }
    }

    private func evaluate(_ clause: Clause, _ bindings: [String: ContractExpr], _ facts: ContractFacts, _ path: String, _ token: ContractToken, owner: Function) {
        let condition = clause.expression.replacing(bindings)
        let proof = facts.prove(condition)
        guard proof != true else {
            return
        }
        let location = "\(owner.path):\(clause.annotation.range.start.line + 1)"
        let reason = proof == nil ? "Unverified" : "Violated"
        report(path, token.range, "\(reason) \(owner.syntax.name) \(clause.text) declared at \(location).", uncertain: proof == nil)
    }

    private func calls(_ caller: Function, _ tokens: [ContractToken], _ range: Range<Int>, _ facts: ContractFacts) {
        calls(caller.path, tokens, range, facts, caller: caller)
    }

    private func calls(_ path: String, _ tokens: [ContractToken], _ range: Range<Int>, _ facts: ContractFacts, caller: Function? = nil) {
        for index in range where tokens[index].kind == .identifier && index + 1 < range.upperBound && tokens[index + 1].text == "(" {
            let namespace = index >= 2 && tokens[index - 1].text == "." ? tokens[index - 2].text : nil
            let name = tokens[index].text
            guard caller?.syntax.parameters.contains(where: { $0.name == name }) != true,
                  let target = resolve(path, name, namespace: namespace), !target.requirements.isEmpty,
                  let end = Self.match(tokens, index + 1) else { continue }
            var parts: [Range<Int>] = []
            var start = index + 2
            var depth = 0
            for pos in start..<end {
                switch tokens[pos].text {
                case "(", "[", "{": depth += 1
                case ")", "]", "}": depth -= 1
                case "," where depth == 0:
                    parts.append(start..<pos)
                    start = pos + 1
                default: break
                }
            }
            parts.append(start..<end)
            var bindings: [String: ContractExpr] = [:]
            for (offset, param) in target.syntax.parameters.enumerated() {
                bindings[param.name] = parts.indices.contains(offset) ? ContractExpr.parse(tokens[parts[offset]]) : .unknown
            }
            for clause in target.requirements {
                let position = target.syntax.parameters.firstIndex { clause.expression.mentions($0.name) } ?? 0
                let token = parts.indices.contains(position) && !parts[position].isEmpty ? tokens[parts[position].lowerBound] : tokens[index]
                evaluate(clause, bindings, facts, path, token, owner: target)
            }
        }
    }

    /// Follow structured branches. A return in the taken arm leaves the inverse
    /// guard in scope for the remainder of the caller.
    private func visit(_ function: Function, _ tokens: [ContractToken], _ range: Range<Int>, _ facts: inout ContractFacts, depth: Int) -> Bool {
        guard depth < 40 else {
            report(function.path, function.syntax.range, "Unverified deeply nested control flow.", uncertain: true)
            return false
        }
        var index = range.lowerBound
        while index < range.upperBound && facts.possible {
            let token = tokens[index]
            if token.text == "if", index + 1 < range.upperBound, tokens[index + 1].text == "(",
               let close = Self.match(tokens, index + 1), close + 1 < range.upperBound, tokens[close + 1].text == "{",
               let end = Self.match(tokens, close + 1), end < range.upperBound {
                let test = (index + 2)..<close
                calls(function, tokens, test, facts)
                let condition = ContractExpr.parse(tokens[test])
                var yes = facts
                var no = facts
                yes.assume(condition)
                no.assume(condition, false)
                let exits = !yes.possible || visit(function, tokens, (close + 2)..<end, &yes, depth: depth + 1)
                index = end + 1
                var otherExits = !no.possible
                if index + 1 < range.upperBound, tokens[index].text == "else", tokens[index + 1].text == "{",
                   let other = Self.match(tokens, index + 1), other < range.upperBound {
                    otherExits = otherExits || visit(function, tokens, (index + 2)..<other, &no, depth: depth + 1)
                    index = other + 1
                }
                if exits && otherExits {
                    return true
                }
                if exits { facts = no } else if otherExits { facts = yes } else { facts = ContractFacts() }
                continue
            }
            // A loop may run zero times. Check its body without propagating
            // mutable values across iterations or treating an inner return as unconditional.
            if ["while", "for", "if"].contains(token.text), index + 1 < range.upperBound,
               tokens[index + 1].text == "(", let close = Self.match(tokens, index + 1), close + 1 < range.upperBound {
                let test = (index + 2)..<close
                calls(function, tokens, test, facts)
                let start = close + 1
                let braced = tokens[start].text == "{"
                let stop = braced ? Self.match(tokens, start) : tokens[start..<range.upperBound].firstIndex { $0.text == ";" }
                if let stop, stop < range.upperBound {
                    var bodyFacts = token.text == "if" ? facts : ContractFacts()
                    if token.text != "for" { bodyFacts.assume(ContractExpr.parse(tokens[test])) }
                    let body = (braced ? start + 1 : start)..<stop
                    _ = visit(function, tokens, body, &bodyFacts, depth: depth + 1)
                    facts = ContractFacts()
                    index = stop + 1
                    continue
                }
            }
            let end = tokens[index..<range.upperBound].firstIndex { $0.text == ";" } ?? range.upperBound
            let statement = index..<end
            calls(function, tokens, statement, facts)
            if token.text == "return" {
                let expression = ContractExpr.parse(tokens[statement.dropFirst()])
                for clause in function.guarantees {
                    evaluate(clause, ["result": expression], facts, function.path, token, owner: function)
                }
                return true
            }
            if tokens[statement].contains(where: { $0.text == "{" }), let clause = function.guarantees.first {
                report(function.path, token.range, "Unverified \(clause.text) in unsupported control flow.", uncertain: true)
            }
            if ["var", "let", "const"].contains(token.text), index + 1 < end,
               let assignment = tokens[statement].firstIndex(where: { $0.text == "=" }) {
                let value = ContractExpr.parse(tokens[(assignment + 1)..<end])
                facts.bind(tokens[index + 1].text, to: value)
            } else if tokens[statement].contains(where: { ["=", "++", "--", "for", "while", "{"].contains($0.text) }) {
                facts = ContractFacts()
                if index + 1 < end, tokens[index + 1].text == "=" {
                    facts.bind(token.text, to: ContractExpr.parse(tokens[(index + 2)..<end]))
                }
            }
            index = end + 1
        }
        return false
    }

    private func checkEffects(_ function: Function, _ effect: String, _ visited: inout Set<String>, chain: [String]) {
        let path = function.path
        guard let tokens = documents[path]?.tokens else {
            return
        }
        let route = chain + [function.syntax.name]
        let description = "@\(effect) via " + route.joined(separator: " -> ")
        guard route.count <= 40, !chain.contains(function.syntax.name) else {
            report(path, function.syntax.range, "Unverified recursive \(description).", uncertain: true)
            return
        }
        guard visited.insert(function.key).inserted else {
            return
        }
        var locals = Set(function.syntax.parameters.map(\.name))
        let pure = effect == "pure"
        for index in function.body {
            let token = tokens[index]
            let name = token.text
            let prev = index > 0 ? tokens[index - 1].text : ""
            let next = index + 1 < tokens.count ? tokens[index + 1].text : ""
            if ["var", "let", "const"].contains(prev) { locals.insert(name) }
            if !pure, regionalAllocations[path]?.contains(token.startOffset) == true {
                report(path, token.range, "Regional allocation or lazy initialization violates \(description).")
            }
            if !pure, (name == "[" && ["=", "return", "(", ",", ":"].contains(prev)) || ["new", "func"].contains(name) {
                report(path, token.range, "Heap construction violates \(description).")
            }
            guard token.kind == .identifier else { continue }
            if ["if", "while", "for", "return", "var", "let", "const", "true", "false", "null", "Int", "Bool", "Float"].contains(name) { continue }
            if next == "(" {
                let namespace = prev == "." && index >= 2 ? tokens[index - 2].text : nil
                if pure && ["print", "random", "time", "spawn", "despawn", "setValue"].contains(name) {
                    report(path, token.range, "External effect \(name) violates \(description).")
                } else if !locals.contains(name), let target = resolve(path, name, namespace: namespace) {
                    checkEffects(target, effect, &visited, chain: route)
                } else {
                    report(path, token.range, "Unverified call \(name) in \(description).", uncertain: true)
                }
            } else if pure, !locals.contains(name) || prev == "." {
                let suffix = index + 2 < tokens.count ? tokens[index + 2].text : ""
                let assignment = next == "=" && suffix != "=" || ["+", "-", "*", "/", "%"].contains(next) && suffix == "="
                if assignment || ["world", "Time", "context"].contains(name) || documents[path]?.bindings.contains(where: { $0.syntax.name == name && !$0.syntax.isConstant }) == true {
                    report(path, token.range, "External state \(name) violates \(description).")
                } else if prev == "." || next != "." {
                    report(path, token.range, "Unverified access to \(name) in \(description).", uncertain: true)
                }
            }
        }
    }
}
