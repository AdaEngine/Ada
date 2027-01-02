extension LifetimeFlow {
    func lookup(_ name: String) -> Value {
        if let local = bindings[name] {
            return local
        }
        if let slot = program.slot(name, in: file, owner: owner) {
            return slot.value
        }
        if let owner, let (_, type) = program.type(owner, from: file),
            let member = type.bindings.first(where: { $0.syntax.name == name }) {
            return inherited(binding(member, in: file), from: member, in: file, instance: true)
        }
        let (source, key) = program.imported(name, from: file) ?? (file, name)
        if let global = source.document.bindings.first(where: { $0.syntax.name == key }) {
            return inherited(binding(global, in: source), from: global, in: source, instance: false)
        }
        return .unknown
    }

    /// Infer stored data from declarations without executing arbitrary initializers.
    func binding(_ member: AdaScriptParsedBinding, in source: LifetimeFile) -> Value {
        if let query = member.syntax.annotations.first(where: { $0.name == "query" }) {
            // Only a for-loop may create a row. Its traversal token cannot
            // be advanced manually or forwarded to an opaque helper.
            let origin = Origin(limit: .iteration, name: member.syntax.name, path: source.path, range: query.range)
            return .init(type: .query(query.arguments), origin: origin)
        }
        if let type = member.syntax.declaredType {
            return .init(type: type)
        }
        guard let range = member.initializerRange else {
            return .unknown
        }
        return .init(type: literal(range, in: source))
    }

    func literal(_ range: Range<Int>, in source: LifetimeFile) -> AdaScriptType {
        guard let first = range.first else {
            return .unknown
        }
        if source[first] == "[", let close = source.pairs[first] {
            let parts = source.split((first + 1)..<close)
            guard let item = parts.first else {
                return .list(.unknown)
            }
            let element = literal(item, in: source)
            return .list(parts.dropFirst().allSatisfy { literal($0, in: source) == element } ? element : .unknown)
        }
        if source[first + 1] == "(", let (_, type) = program.type(source[first], from: source) {
            return .named(type.syntax.name)
        }
        return primitive(source.tokens[first])
    }

    func primitive(_ token: AdaScriptAnalysisToken) -> AdaScriptType {
        switch token.kind {
        case .number: token.text.contains(".") ? .float : .int
        case .string: .string
        default:
            switch token.text {
            case "true", "false": .bool
            case "null": .null
            default: .unknown
            }
        }
    }

    func field(_ base: Value, _ index: Int, from start: Int, writing: Bool) -> Value {
        let name = file[index]
        switch base.type {
        case .list where name == "count":
            if writing, base.restricted { fail(index, "mutation", "List count is read-only.", base) }
            return .init(type: .int)
        case .queryRow(let names):
            if writing {
                fail(index, "mutation", "Cannot replace a query row or one of its component views.", base)
            }
            if name == "id" {
                return .init(type: .int)
            }
            for entry in names {
                let parts = entry.split(separator: " ")
                guard let first = parts.first else { continue }
                let alias = parts.count > 1 ? String(parts.last ?? first) : first.prefix(1).lowercased() + first.dropFirst()
                if name == alias {
                    return base.projecting(.named(String(first)))
                }
            }
        case .named(let typeName):
            if let (source, type) = program.dataType(typeName, from: file),
                let position = type.bindings.firstIndex(where: { $0.syntax.name == name }) {
                // A regional constructor packs fields in declaration order. A borrow
                // may also be an ordinary instance, which still needs named lookup.
                if base.regional {
                    let access = file.tokens[index - 1].startOffset..<file.tokens[index].endOffset
                    let site = program.site(file, index, index, writing ? "write field" : "read field", base.origin)
                    program.change(file, access, site + "[\(position)]")
                }
                let value = binding(type.bindings[position], in: source)
                return value.restricted ? value : base.projecting(value.type == .null ? .unknown : value.type)
            }
            if base.restricted, program.components.contains(typeName), program.type(typeName, from: file) == nil {
                // Reflection supplies an owned field value, but its kind is only known
                // to the host. A primitive check must precede any use as a scalar.
                guard !["get", "set", "shader", "assignShader", "class", "meta", "bind", "isa"].contains(name) else {
                    fail(index, "unverified", "A component method cannot be extracted from this view.", base)
                    return .unknown
                }
                if !writing {
                    let begin = file.tokens[start].startOffset
                    let end = file.tokens[index].endOffset
                    program.change(file, begin..<begin, "__adaLifetimeRuntime.__adaLifetimeScalar(")
                    program.change(file, end..<end, ")")
                }
                return .init(type: .reflectedScalar)
            }
        default: break
        }
        if case .query = base.type {
            fail(index, "unverified", "Use a for-loop to access a query.", base)
        } else if base.regional || base.limit == .borrow {
            fail(index, "unverified", "Unknown field '\(name)' on checked storage.", base)
        }
        return base.projecting(.unknown)
    }

    func expression(_ range: Range<Int>, into origin: Origin? = nil, writing: Bool = false) -> Value {
        guard let start = range.first else {
            return .init(type: .void)
        }
        if file[start] == "func" || file[start] == "async" {
            checkCapture(range)
            return .unknown
        }
        if !writing, let op = assignment(in: range) {
            let prefix = op.lowerBound == start && op.count == 2
            let target = prefix ? op.upperBound..<range.upperBound : start..<op.lowerBound
            let result = expression(target, writing: true)
            let source = prefix ? Value.unknown : expression(op.upperBound..<range.upperBound)
            if result.restricted || source.restricted {
                fail(
                    op.lowerBound,
                    "unverified",
                    "A nested assignment can expose a restricted value.",
                    result.restricted ? result : source
                )
            }
            return .unknown
        }
        var cursor = start
        let end = range.upperBound
        var value: Value
        let token = file.tokens[start]
        verifyHiddenUse(start)
        if file[start] == "(", let close = file.pairs[start], close < end {
            value = expression((start + 1)..<close, writing: writing)
            cursor = close + 1
        } else if file[start] == "[", let close = file.pairs[start], close < end {
            if let origin, close + 1 == end {
                return scopedList(start, close: close, origin: origin)
            }
            let entries = file.split((start + 1)..<close)
            let dictionary = entries.contains { file.split($0, at: ":").count > 1 }
            let elements = entries.flatMap { file.split($0, at: ":") }.map { part -> Value in
                let element = expression(part)
                if element.restricted { fail(part.lowerBound, "escape", "Cannot embed a reference in managed storage.", element) }
                return element
            }
            let first = elements.first?.type ?? .unknown
            let key = LifetimeTarget.Key(path: file.path, start: token.range.start)
            for element in elements {
                if let alias = element.managed { linkManaged(key, alias) }
            }
            value =
                dictionary
                ? .unknown
                : .init(
                    type: .list(elements.allSatisfy { $0.type == first } ? first : .unknown),
                    managed: key,
                    evidence: Set(elements.flatMap(\.evidence))
                )
            cursor = close + 1
        } else if ["!", "-", "+", "~", "await"].contains(file[start]) {
            if file[start] == "await",
                let held = bindings.values.filter(\.restricted).min(by: {
                    ($0.origin?.name ?? "") < ($1.origin?.name ?? "")
                }) {
                fail(
                    start,
                    "escape",
                    "Cannot carry this reference across a suspension.",
                    held,
                    hint: "End its lexical block before await and fetch fresh data afterwards."
                )
            }
            value = expression((start + 1)..<end)
            if value.restricted { fail(start, "unverified", "Unsupported operation on a reference.", value) }
            return value
        } else if token.kind == .identifier, bindings[file[start]] == nil, file[start + 1] == ".",
            file[start + 3] == "(", let close = file.pairs[start + 3], close < end,
            let (_, type) = program.type(file[start + 2], from: file, namespace: file[start]) {
            let fixed = program.storage(type.syntax.annotations).flatMap { Value.Limit(rawValue: $0.name) }
            if let limit = fixed ?? (close + 1 == end ? origin?.limit : nil) {
                if let origin, origin.limit != limit { fail(start, "storage", "A class lifetime cannot be overridden.") }
                let context = origin ?? Origin(limit: limit, name: type.syntax.name, path: file.path, range: token.range)
                value = scopedRecord(start + 2, close: close, origin: context, qualifier: start)
            } else {
                _ = call(start + 2, arguments: file.split((start + 4)..<close), receiver: .unknown)
                value = .init(type: .named(type.syntax.name))
            }
            cursor = close + 1
        } else if token.kind == .identifier, file[start + 1] == "(", let close = file.pairs[start + 1], close < end {
            let fixed = program.regionOfClass(file[start], in: file)
            if bindings[file[start]] != nil, fixed != nil || (origin != nil && program.type(file[start], from: file) != nil) {
                fail(
                    start,
                    "unverified",
                    "A local binding hides the constructor '\(file[start])'.",
                    hint: "Rename the local binding or use the qualified class name."
                )
                return .unknown
            }
            if let scope = fixed ?? (close + 1 == end ? origin?.limit : nil), program.type(file[start], from: file) != nil {
                if let fixed, let origin, fixed != origin.limit {
                    fail(start, "storage", "A class lifetime cannot be overridden.")
                }
                let context = origin ?? Origin(limit: scope, name: file[start], path: file.path, range: token.range)
                value = scopedRecord(start, close: close, origin: context)
            } else {
                value = call(start, arguments: file.split((start + 2)..<close), receiver: nil)
            }
            cursor = close + 1
        } else {
            let type = primitive(token)
            if let slot = resolveSlot(start) {
                value = readSlot(slot, start: start, end: start)
            } else if start + 2 < end, file[start + 1] == ".", file[start] == "self" || bindings[file[start]] == nil,
                let slot = resolveSlot(start + 2, namespace: file[start] == "self" ? nil : file[start]) {
                value = readSlot(slot, start: start, end: start + 2)
                cursor = start + 3
            } else {
                if token.kind == .identifier { verifyReference(start) }
                value = type == .unknown ? lookup(token.text) : .init(type: type)
            }
            cursor = max(cursor, start + 1)
        }
        while cursor < end {
            let parent = value
            if writing, let origin = value.origin, capturedOrigins.contains(origin) {
                fail(start, "mutation", "A synchronous callback can only read captured storage.", value)
            }
            if writing, value.limit == .borrow {
                fail(start, "mutation", "Cannot write through a read-only parameter or alias.", value)
            }
            if file[cursor] == ".", cursor + 1 < end {
                let name = cursor + 1
                if file[name + 1] == "(", let close = file.pairs[name + 1], close < end {
                    value = call(name, arguments: file.split((name + 2)..<close), receiver: value)
                    cursor = close + 1
                } else {
                    if value.limit == .noescape { fail(name, "unverified", "Cannot inspect a callback.", value) }
                    if value.restricted,
                        ["push", "pop", "remove", "append", "set", "clear", "class", "meta", "bind"].contains(file[name]) {
                        fail(name, "unverified", "Cannot extract a method or reflect on this reference.", value)
                    }
                    verifyReference(name, on: value)
                    value = field(value, name, from: start, writing: writing && name + 1 == end)
                    cursor += 2
                }
            } else if file[cursor] == "[", let close = file.pairs[cursor], close < end {
                let operation = writing && close + 1 == end ? "write index" : "read index"
                let site = program.site(file, cursor, close, operation, value.origin)
                if !site.isEmpty {
                    let token = file.tokens[cursor]
                    program.change(file, token.startOffset..<token.endOffset, site + "[")
                }
                let key = expression((cursor + 1)..<close)
                if key.restricted { fail(cursor, "unverified", "Cannot use a restricted index.", key) }
                if case .list(let element) = value.type {
                    if value.restricted {
                        require(key, at: cursor)
                        if key.type != .int {
                            fail(cursor, "unverified", "A checked list requires an integer index.", value, hint: "Pass a typed Int.")
                        }
                    }
                    value = value.projecting(element)
                } else {
                    if value.restricted { fail(cursor, "unverified", "Unknown indexed access.", value) }
                    value = value.projecting(.unknown)
                }
                cursor = close + 1
            } else {
                let op = file[cursor]
                var next = cursor + 1
                if file[next] == "=" || (["|", "&"].contains(op) && file[next] == op) { next += 1 }
                let right = next < end ? expression(next..<end) : .unknown
                if value.restricted || right.restricted {
                    fail(cursor, "unverified", "Cannot verify '\(op)' on this reference.", value.restricted ? value : right)
                }
                let evidence = value.evidence.union(right.evidence)
                if ["=", "<", ">", "!", "&", "|"].contains(op) {
                    return .init(type: .bool, evidence: evidence)
                }
                if value.type.isLifetimeScalar, right.type.isLifetimeScalar,
                    value.type == .reflectedScalar || right.type == .reflectedScalar {
                    return .init(type: .reflectedScalar, evidence: evidence)
                }
                if value.type == .float || right.type == .float {
                    return .init(type: .float, evidence: evidence)
                }
                return value.type == right.type ? .init(type: value.type, evidence: evidence) : .unknown
            }
            // A scalar read detaches. Its lvalue still belongs to the container.
            if writing, cursor == end {
                if parent.regional || parent.limit == .borrow { value.origin = parent.origin }
                if let identity = parent.managed { value.managed = identity }
            }
        }
        return value
    }

    func checkCapture(_ range: Range<Int>) {
        for index in range where file.tokens[index].kind == .identifier && file[index - 1] != "." {
            verifyHiddenUse(index)
            let name = file[index]
            let value = lookup(name)
            if bindings[name] != nil {
                escapingCaptures.insert(name)
                if let key = value.managed { invalidateShape(key, at: index) }
            }
            if program.regionOfClass(name, in: file) != nil {
                fail(index, "unverified", "An unchecked closure cannot construct a regional value.")
            }
            if file[index] == "self", checkingLifetime {
                fail(index, "unverified", "An escaping or suspended closure cannot capture this receiver.")
            }
            if value.restricted {
                fail(index, "escape", "An escaping or suspended closure captures this reference.", value)
            }
        }
    }
}
