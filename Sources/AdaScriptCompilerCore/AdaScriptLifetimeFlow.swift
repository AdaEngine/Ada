/// A deadline follows storage, including references reached by projections.
/// Detached primitive results deliberately have no origin.
struct LifetimeValue: Equatable, Sendable {
    enum Limit: String, Sendable { case borrow, noescape, iteration, frame, scene }

    /// Aliases share an immutable declaration and its source coordinates.
    final class Origin: Hashable, Sendable {
        let limit: Limit
        let name: String
        let path: String
        let range: AdaScriptSourceRange

        init(limit: Limit, name: String, path: String, range: AdaScriptSourceRange) {
            self.limit = limit
            self.name = name
            self.path = path
            self.range = range
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(path)
            hasher.combine(range)
            hasher.combine(name)
            hasher.combine(limit)
        }

        static func == (lhs: Origin, rhs: Origin) -> Bool {
            lhs === rhs || (lhs.limit == rhs.limit && lhs.name == rhs.name && lhs.path == rhs.path && lhs.range == rhs.range)
        }
    }

    var type: AdaScriptType
    var origin: Origin?
    // Managed references have no deadline. Keep an alias identity solely to
    // invalidate a future typed loan after an incompatible dynamic write.
    var managed: LifetimeTarget.Key?
    var evidence: Set<LifetimeTarget.Key> = []
    var limit: Limit? { origin?.limit }
    var restricted: Bool { origin != nil }
    var regional: Bool { limit == .frame || limit == .scene }
    static let unknown = Self(type: .unknown)

    func projecting(_ result: AdaScriptType) -> Self {
        // A null-initialized data field or list can later hold a reference.
        // Only a proven primitive loses its source lifetime on projection.
        Self(
            type: result == .null && restricted ? .unknown : result,
            origin: result.isLifetimeScalar ? nil : origin,
            managed: result.isRegionReference ? managed : nil,
            evidence: evidence
        )
    }
}

extension AdaScriptLifetimeAnalysis {
    func imported(_ name: String, from file: LifetimeFile, namespace: String? = nil) -> (LifetimeFile, String)? {
        for item in file.document.syntax.imports {
            guard case .source(let target) = try? AdaScriptModulePaths.resolveImport(item.path, from: file.path),
                let imported = files.first(where: { $0.path == target })
            else { continue }
            switch item.kind {
            case .selected(let names) where namespace == nil:
                if let binding = names.first(where: { $0.localName == name }) {
                    return (imported, binding.name)
                }
            case .namespace(let alias) where alias == namespace:
                return (imported, name)
            default: continue
            }
        }
        return nil
    }

    func type(_ name: String, from file: LifetimeFile, namespace: String? = nil) -> (LifetimeFile, AdaScriptParsedType)? {
        let binding = imported(name, from: file, namespace: namespace)
        if namespace != nil, binding == nil {
            return nil
        }
        let (target, key) = binding ?? (file, name)
        guard let type = target.document.types.first(where: { $0.syntax.name == key }) else {
            return nil
        }
        return (target, type)
    }

    /// Names on projected data are already canonical, including records
    /// obtained through a renamed import or a namespace constructor.
    func dataType(_ name: String, from file: LifetimeFile) -> (LifetimeFile, AdaScriptParsedType)? {
        if let direct = type(name, from: file) {
            return direct
        }
        var candidates: [String: (LifetimeFile, AdaScriptParsedType)] = [:]
        for item in file.document.syntax.imports {
            guard case .source(let target) = try? AdaScriptModulePaths.resolveImport(item.path, from: file.path),
                let source = files.first(where: { $0.path == target }),
                let type = source.document.types.first(where: { $0.syntax.name == name })
            else { continue }
            if case .selected(let names) = item.kind, !names.contains(where: { $0.name == name }) { continue }
            candidates[source.path] = (source, type)
        }
        return candidates.count == 1 ? candidates.values.first : nil
    }

    func checkBodies() {
        for file in files {
            for (owner, function) in file.functions {
                guard let body = function.bodyRange else { continue }
                let flow = LifetimeFlow(program: self, file: file, owner: owner)
                flow.check(function.syntax, body: body)
            }
        }
        // A signature alone is not evidence that a dynamic function returns
        // a scalar on every path. All call sites are known after the first pass.
        for file in files where !directCallbacks.isEmpty {
            for function in file.document.functions {
                let syntax = function.syntax
                guard directCallbacks.contains(.init(path: file.path, start: syntax.range.start)),
                    let body = function.bodyRange, let result = syntax.returnType
                else { continue }
                let flow = LifetimeFlow(program: self, file: file, owner: nil)
                flow.callbackResult = result
                flow.check(syntax, body: body)
                if result != .void, !flow.didReturn {
                    report(
                        file,
                        syntax.range,
                        "signature",
                        "Missing callback result in '\(syntax.name)'.",
                        "Return \(result.displayName) on every path."
                    )
                }
            }
        }
    }
}

/// Intraprocedural flow. Globals and stored fields are resolved separately from locals.
/// Each lexical block gets its own bindings. Outer assignments survive a block exit.
final class LifetimeFlow {
    typealias Value = LifetimeValue
    typealias Origin = Value.Origin
    let program: AdaScriptLifetimeAnalysis
    let file: LifetimeFile
    let owner: String?
    var bindings: [String: Value] = [:]
    var parameters = Set<String>()
    var callbackResult: AdaScriptType?
    var didReturn = false
    var captured = Set<String>()
    var capturedOrigins = Set<Origin>()
    var escapingCaptures = Set<String>()
    var changedShapes = Set<LifetimeTarget.Key>()
    var managedAliases: [LifetimeTarget.Key: Set<LifetimeTarget.Key>] = [:]
    var receiverCalls: [Key: Set<Key>] = [:]
    var globalValues = Set<Key>()
    var declaredResult: AdaScriptType?
    var iterating: [Origin] = []
    var asynchronous = false
    var currentFunction: LifetimeTarget.Key?
    var outerRowBindings: [Origin: Set<String>] = [:]
    var erased = Set<String>()
    var possibleAliases: [Origin: Set<Origin>] = [:]

    init(program: AdaScriptLifetimeAnalysis, file: LifetimeFile, owner: String?) {
        self.program = program
        self.file = file
        self.owner = owner
    }

    func fail(_ index: Int, _ reason: String, _ detail: String, _ value: Value = .unknown, hint: String? = nil) {
        guard file.tokens.indices.contains(index) else {
            return
        }
        let origin = value.origin.map { " '\($0.name)' declared at \($0.path):\($0.range.start.line + 1)." } ?? ""
        let repair: String
        switch reason {
        case "mutation": repair = "Write through the original owner after the helper returns."
        case "signature": repair = "Pass a live value or a synchronous function matching the declared parameter type."
        case "storage": repair = "Use a fresh value from the same region or copy a number."
        case "escape": repair = "Copy a detached scalar or invoke the callback synchronously."
        default: repair = "Use a directly resolved, checked synchronous helper."
        }
        program.report(file, file.tokens[index].range, reason, detail + origin, hint ?? repair)
    }

    func check(_ function: AdaScriptFunctionSyntax, body: Range<Int>) {
        asynchronous = function.isAsync
        currentFunction = .init(path: file.path, start: function.range.start)
        declaredResult = function.returnType
        if let owner {
            let receiver = Key(path: file.path, start: function.range.start, receiver: true)
            bindings["self"] = .init(type: .named(owner), managed: receiver)
        }
        for parameter in function.parameters {
            var value = Value(type: parameter.declaredType ?? .unknown)
            if parameter.lifetime == nil, let type = parameter.declaredType {
                let key = Key(path: file.path, start: parameter.range.start)
                value.evidence.insert(key)
                if type.isRegionReference { value.managed = key }
            }
            if parameter.declaredType == .any { erased.insert(parameter.name) }
            if let restriction = parameter.lifetime {
                parameters.insert(parameter.name)
                value.origin = .init(
                    limit: restriction == .borrow ? .borrow : .noescape,
                    name: parameter.name,
                    path: file.path,
                    range: parameter.lifetimeRange ?? parameter.range
                )
            }
            bindings[parameter.name] = value
            if parameter.lifetime == nil, case .list = value.type, let type = parameter.typeRange,
                let index = file.indices[type.start], let finish = file.ends[type.end] {
                program.change(file, file.tokens[index].startOffset..<file.tokens[finish].endOffset, "List")
            }
        }
        statements(body)
        if !didReturn, let declaredResult, declaredResult != .void, let currentFunction {
            program.effects.invalidate(
                currentFunction,
                at: file,
                function.range,
                "The result of '\(function.name)' is missing on a path used by a checked call."
            )
        }
    }

    func statements(_ body: Range<Int>) {
        var index = body.lowerBound
        while index < body.upperBound {
            let start = index
            let word = file[start]
            if word == ";" || word == "else" {
                index += 1
            } else if word == "{", let close = file.pairs[start] {
                block((start + 1)..<close)
                index = close + 1
            } else if word == "repeat" {
                index = repeatStatement(start, end: body.upperBound)
            } else if ["if", "while", "for", "switch"].contains(word),
                let next = control(start, end: body.upperBound) {
                index = next
            } else {
                let end = statementEnd(start, end: body.upperBound)
                statement(start..<end)
                index = end
            }
            index = max(start + 1, index)
        }
    }

    func statementEnd(_ start: Int, end: Int) -> Int {
        var index = start
        while index < end {
            if file[index] == ";" {
                return index
            }
            if index > start, startsStatement(index, after: start) {
                return index
            }
            index = max(index, file.pairs[index] ?? index) + 1
        }
        return end
    }

    // Gravity accepts adjacent statements without a semicolon, even on one line.
    // Paired arguments and subscripts are consumed by statementEnd as a unit.
    func startsStatement(_ index: Int, after start: Int) -> Bool {
        let word = file[index]
        if word == "@" || word == "else" || word == "case" || word == "default" {
            return true
        }
        let previous = file[index - 1]
        if previous == "continue" || previous == "break" {
            return true
        }
        if ["is", "as", "in"].contains(word) || ![.identifier, .number, .string].contains(file.tokens[index].kind) {
            return false
        }
        if index == start + 2 && file[start] == "@" {
            return false
        }
        if ["var", "let", "const", "func", "return", "yield", "throw", "await", "async", "new", "is", "as", "in"].contains(previous) {
            return false
        }
        return [")", "]", "}"].contains(previous) || [.identifier, .number, .string].contains(file.tokens[index - 1].kind)
    }

    func switchBody(_ body: Range<Int>) {
        var index = body.lowerBound
        var first = index
        while index < body.upperBound {
            if file[index] == "case" || file[index] == "default" {
                if index > first { block(first..<index) }
                first = index + 1
                index = first
                while index < body.upperBound, file[index] != ":" {
                    index = max(index, file.pairs[index] ?? index) + 1
                }
                let label = expression(first..<index)
                if label.restricted { fail(first, "unverified", "Cannot compare a restricted case label.", label) }
                first = index + 1
            }
            index = max(index, file.pairs[index] ?? index) + 1
        }
        if first < body.upperBound { block(first..<body.upperBound) }
    }

    func block(_ range: Range<Int>, loopVariable: (String, Value)? = nil) {
        let outer = bindings
        let parentErased = erased
        defer { erased = parentErased }
        if let (name, value) = loopVariable { bindings[name] = value }
        statements(range)
        // A path through the block can shorten a lifetime. Never let a different
        // path, including a zero-trip loop, widen an existing restriction.
        let changed = bindings
        bindings = outer
        for (name, previous) in outer where name != loopVariable?.0 {
            if let value = changed[name], let key = previous.managed, value != previous {
                if let alias = value.managed { linkManaged(key, alias) }
                if !compatible(previous.type, value.type) { invalidateShape(key, at: range.lowerBound) }
            }
            if let value = changed[name] { bindings[name]?.evidence.formUnion(value.evidence) }
            guard let value = changed[name], value.restricted, previous != value else { continue }
            if previous.restricted, previous.limit != value.limit {
                fail(range.lowerBound, "unverified", "Conflicting lifetimes at control-flow join.", previous)
            } else if let old = previous.origin, let new = value.origin {
                link(old, new)
            } else if value.regional, previous.type != .null {
                // A checked offset is valid only when every path supplies a
                // regional value. A managed object requires named lookup.
                fail(
                    range.lowerBound,
                    "unverified",
                    "Cannot merge ordinary and regional storage for '\(name)'.",
                    value,
                    hint: "Use the same storage marker on both paths or copy a scalar in each branch."
                )
            } else if !previous.restricted {
                bindings[name] = value
            }
        }
    }

    // The analysis lexer can include consecutive dots in a numeric token.
    // Verify each endpoint separately, including forms like 0..<items.count.
    func integerRange(_ range: Range<Int>) -> Bool {
        var index = range.lowerBound
        while index < range.upperBound {
            let token = file[index]
            var next = index
            var leftLiteral = false
            var rightLiteral = false
            if file.tokens[index].kind == .number, let dots = token.firstIndex(of: "."), token[dots...].hasPrefix("..") {
                guard Int(token[..<dots]) != nil else {
                    return false
                }
                leftLiteral = true
                let suffix = token[dots...].dropFirst(2)
                next += 1
                if suffix.isEmpty {
                    guard file[next] == "<" || file[next] == "." else {
                        return false
                    }
                    next += 1
                } else {
                    guard suffix.first == "." else {
                        return false
                    }
                    if suffix.count > 1 {
                        guard Int(suffix.dropFirst()) != nil, next == range.upperBound else {
                            return false
                        }
                        rightLiteral = true
                    }
                }
            } else if token == ".", file[index + 1] == ".", ["<", "."].contains(file[index + 2]) {
                next += 3
            } else {
                index = max(index, file.pairs[index] ?? index) + 1
                continue
            }
            guard next <= range.upperBound else {
                return false
            }
            let lower = leftLiteral ? Value(type: .int) : expression(range.lowerBound..<index)
            let upper = rightLiteral ? Value(type: .int) : expression(next..<range.upperBound)
            guard lower.type == .int, upper.type == .int else {
                return false
            }
            require(lower, at: index)
            require(upper, at: index)
            return true
        }
        return false
    }

    func repeatStatement(_ start: Int, end: Int) -> Int {
        let first = start + 1
        let braces = file[first] == "{"
        let last = braces ? file.pairs[first] ?? end : statementEnd(first, end: end)
        guard first < last, last < end else {
            fail(start, "unverified", "Cannot establish the body of this repeat loop.")
            return end
        }
        let body = (braces ? first + 1 : first)..<last
        for _ in 0...bindings.count {
            let before = bindings
            block(body)
            if bindings == before { break }
        }
        let marker = braces || file[last] == ";" ? last + 1 : last
        guard file[marker] == "while", marker + 1 < end else {
            fail(start, "unverified", "Cannot establish the condition of this repeat loop.")
            return min(marker, end)
        }
        let test = marker + 1
        let limit = file[test] == "(" ? (file.pairs[test] ?? (end - 1)) + 1 : statementEnd(test, end: end)
        let value = expression(test..<limit)
        if value.restricted { fail(test, "unverified", "Opaque test of a restricted value.", value) }
        return limit
    }

    func control(_ start: Int, end: Int) -> Int? {
        let open = start + 1
        let wrapped = file[open] == "("
        let from = wrapped ? open + 1 : open
        var close = from
        if wrapped {
            close = file.pairs[open] ?? end
        } else {
            while close < end, file[close] != "{", file[close] != ";" {
                if close > from, startsStatement(close, after: from) { break }
                close = max(close, file.pairs[close] ?? close) + 1
            }
        }
        guard from < close, close < end, file[close] != ";" else {
            return nil
        }
        var item: (String, Value)?
        var iteration: Origin?
        if file[start] == "for", let marker = (from..<close).first(where: { file[$0] == "in" }), marker > from {
            let range = (marker + 1)..<close
            let integers = integerRange(range)
            let collection = integers ? Value.unknown : expression(range)
            if integers {
                item = (file[marker - 1], .init(type: .int))
            } else if case .query(let components) = collection.type {
                let origin = Origin(limit: .iteration, name: file[marker - 1], path: file.path, range: file.tokens[marker - 1].range)
                item = (file[marker - 1], .init(type: .queryRow(components), origin: origin))
            } else if case .list(let element) = collection.type {
                item = (file[marker - 1], collection.projecting(element))
                iteration = collection.origin
            } else if collection.restricted {
                fail(
                    marker + 1,
                    "unverified",
                    "The borrowed collection has no verified element type.",
                    collection,
                    hint: "Declare the element type or initialize the list with typed data."
                )
            }
        } else {
            let value = expression(from..<close)
            if value.restricted { fail(from, "unverified", "Opaque test of a restricted value.", value) }
        }
        let begin = wrapped ? close + 1 : close
        guard begin < end else {
            return nil
        }
        let braces = file[begin] == "{"
        let limit = braces ? file.pairs[begin] ?? end : statementEnd(begin, end: end)
        let returnedBefore = didReturn
        didReturn = false
        let row = item?.1.limit == .iteration ? item?.1.origin : nil
        if let row { outerRowBindings[row] = Set(bindings.keys) }
        if let iteration { iterating.append(iteration) }
        let body = (braces ? begin + 1 : begin)..<limit
        let loop = file[start] == "for" || file[start] == "while"
        // On the next trip an assignment at the bottom of the loop can
        // restrict a read at the top. Each pass only shortens a binding.
        for _ in 0...bindings.count {
            let before = bindings
            if file[start] == "switch" {
                switchBody(body)
            } else {
                block(body, loopVariable: item)
            }
            if !loop || bindings == before { break }
        }
        if iteration != nil { iterating.removeLast() }
        if let row { outerRowBindings[row] = nil }
        let thenReturns = didReturn
        var after = braces || file[limit] == ";" ? limit + 1 : limit
        didReturn = false
        if file[start] == "if", after + 1 < end, file[after] == "else" {
            let other = after + 1
            if file[other] == "if", let next = control(other, end: end) {
                after = next
            } else if file[other] == "{", let close = file.pairs[other] {
                block((other + 1)..<close)
                after = close + 1
            } else {
                let close = statementEnd(other, end: end)
                block(other..<close)
                after = file[close] == ";" ? close + 1 : close
            }
        }
        didReturn = returnedBefore || (thenReturns && didReturn)
        return after
    }

    func statement(_ range: Range<Int>) {
        guard let start = range.first else {
            return
        }
        switch file[start] {
        case "@" where ["frame", "scene"].contains(file[start + 1]):
            scopedLocal(range)
        case "return", "yield", "throw":
            let value = expression((start + 1)..<range.upperBound)
            if let currentFunction, let declaredResult {
                establish(currentFunction, expected: declaredResult, actual: value, at: start, in: file)
            }
            if callbackResult != nil { require(value, at: start) }
            if value.restricted {
                fail(start, "escape", "Cannot \(file[start]) this reference.", value)
            } else if let result = callbackResult, result != value.type {
                fail(start, "signature", "Expected a callback result of type \(result.displayName).")
            }
            didReturn = true
        case "var", "let", "const":
            for part in file.split((start + 1)..<range.upperBound) {
                guard let name = part.first else { continue }
                let assignment = part.first { file[$0] == "=" }
                var value = assignment.map { expression(($0 + 1)..<part.upperBound) } ?? .unknown
                let declared = program.declaredType(after: name, before: assignment ?? part.upperBound, in: file)
                if case .list = declared, let assignment, case .list = value.type {
                    value.type = program.checkedType(
                        value.type,
                        declared: declared,
                        range: (assignment + 1)..<part.upperBound,
                        file: file
                    )
                }
                if !value.restricted, value.type.isRegionReference, value.managed == nil {
                    value.managed = .init(path: file.path, start: file.tokens[name].range.start)
                }
                if value.limit == .noescape {
                    fail(name, "escape", "A callback cannot be assigned to a variable.", value)
                }
                if file[name + 1] == ":", AdaScriptType(spelling: file[name + 2]) == .any {
                    erased.insert(file[name])
                    if value.restricted { fail(name, "unverified", "Erasing a lifetime to Any is unsafe.", value) }
                }
                bindings[file[name]] = value
            }
        default:
            if let op = assignment(in: range) {
                if op.lowerBound == start, op.count == 2 {
                    assign(op.upperBound..<range.upperBound, op, range.upperBound..<range.upperBound)
                } else {
                    assign(start..<op.lowerBound, op, op.upperBound..<range.upperBound)
                }
            } else {
                let result = expression(range)
                if result.limit == .noescape { fail(start, "unverified", "Use the callback in a call.", result) }
            }
        }
    }

    func assignment(in range: Range<Int>) -> Range<Int>? {
        var i = range.lowerBound
        while i < range.upperBound {
            if file[i] == "=", !["!", "=", ">", "<"].contains(file[i - 1]), file[i + 1] != "=" {
                let compound = i > range.lowerBound && ["+", "-", "*", "/", "%", "&", "|", "^"].contains(file[i - 1])
                return (compound ? i - 1 : i)..<(i + 1)
            }
            if ["+", "-"].contains(file[i]), file[i + 1] == file[i] {
                return i..<(i + 2)
            }
            i = max(i, file.pairs[i] ?? i) + 1
        }
        return nil
    }

    func assign(_ target: Range<Int>, _ op: Range<Int>, _ rhs: Range<Int>) {
        guard let first = target.first else {
            return
        }
        let name = file[first]
        if target.count == 1, let slot = resolveSlot(first) {
            replaceSlot(slot, start: first, rhs: rhs)
            return
        }
        if target.count == 3, file[first + 1] == ".",
            let slot = resolveSlot(first + 2, namespace: name == "self" ? nil : name) {
            replaceSlot(slot, start: first, rhs: rhs)
            return
        }
        let write = expression(target, writing: true)
        let projected = target.count > 1 && (write.regional || write.managed != nil || write.limit == .borrow)
        let base = projected ? write : lookup(name)
        let value = expression(rhs, into: base.regional ? base.origin : nil)
        if let source = base.origin, capturedOrigins.contains(source) {
            fail(first, "mutation", "A synchronous callback can only read captured storage.", base)
            return
        }
        if parameters.contains(name) || base.limit == .borrow || write.limit == .borrow || base.limit == .noescape {
            fail(first, "mutation", "Cannot write through a read-only parameter or alias.", base)
            return
        }
        if base.regional, let origin = base.origin {
            if target.count == 1 {
                if value.limit != base.limit || !compatible(base.type, value.type) {
                    fail(first, "storage", "Replacement must have the same type and storage owner.", value)
                } else if let reference = value.origin {
                    link(origin, reference)
                    bindings[name] = value
                }
            } else {
                checkStore(value, into: origin, at: first, expected: write.type)
            }
            return
        }
        if target.count == 1, bindings[name] != nil {
            if erased.contains(name), value.restricted {
                fail(first, "unverified", "Erasing a lifetime to Any is unsafe.", value)
            } else if let source = value.origin, outerRowBindings[source]?.contains(name) == true {
                fail(first, "escape", "An iteration reference cannot be assigned outside its loop.", value)
            } else if value.limit == .noescape || ((captured.contains(name) || escapingCaptures.contains(name)) && value.restricted) {
                fail(first, "escape", "Cannot assign a restricted reference to this variable.", value)
            } else if op.count == 1 {
                var replacement = value
                if !replacement.restricted, replacement.type.isRegionReference, replacement.managed == nil {
                    replacement.managed = .init(path: file.path, start: file.tokens[first].range.start)
                }
                bindings[name] = replacement
            }
        } else if value.restricted {
            fail(first, "escape", "Cannot store the reference in '\(name)'.", value)
        } else if let key = base.managed {
            if let alias = value.managed { linkManaged(key, alias) }
            if write.type != .unknown, !compatible(write.type, value.type) { invalidateShape(key, at: first) }
        }
    }
}
