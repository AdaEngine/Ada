import Foundation

extension LifetimeFlow {
    func scopedLocal(_ range: Range<Int>) {
        let start = range.lowerBound
        guard let marker = file.document.syntax.annotations.first(where: { $0.range.start == file.tokens[start].range.start }),
            let limit = Value.Limit(rawValue: marker.name)
        else { return }
        program.claim(marker, in: file)
        let variable = start + 2
        let name = variable + 1
        guard file[variable] == "var", name < range.upperBound, file.tokens[name].kind == .identifier,
            file.split(range).count == 1, let equals = range.first(where: { file[$0] == "=" }),
            equals > name, equals + 1 < range.upperBound
        else {
            fail(start, "storage", "Mark one initialized local var at a time.")
            return
        }
        let origin = Origin(limit: limit, name: file[name], path: file.path, range: marker.range)
        let initializer = (equals + 1)..<range.upperBound
        guard fresh(initializer) else {
            fail(equals, "storage", "An annotation cannot move an existing value into @\(limit.rawValue).")
            return
        }
        var value = expression(initializer, into: origin)
        let declared = program.declaredType(after: name, before: equals, in: file)
        value.type = program.checkedType(value.type, declared: declared, range: initializer, file: file)
        if value.limit != limit || !value.type.isRegionReference {
            fail(name, "storage", "Only fresh data objects and lists can be scoped.")
        }
        if file[name + 1] == ":", AdaScriptType(spelling: file[name + 2]) == .any {
            fail(name, "unverified", "A scoped declaration cannot erase its type.")
        }
        program.change(file, marker.offsets, "")
        bindings[file[name]] = value
    }

    func fresh(_ range: Range<Int>) -> Bool {
        guard let start = range.first, let last = range.last else {
            return false
        }
        if file[start] == "[" {
            return file.pairs[start] == last
        }
        if file[start + 1] == ".", file[start + 3] == "(", file.pairs[start + 3] == last {
            return bindings[file[start]] == nil && program.type(file[start + 2], from: file, namespace: file[start]) != nil
        }
        return file[start + 1] == "(" && file.pairs[start + 1] == last && program.type(file[start], from: file) != nil
    }

    func scopedRecord(_ name: Int, close: Int, origin: Origin, qualifier: Int? = nil) -> Value {
        guard close == name + 2, let (source, type) = program.type(file[name], from: file, namespace: qualifier.map { file[$0] }),
            let initial = program.record(type, in: source, limit: origin.limit, stack: [])
        else {
            fail(name, "storage", "A region needs a plain zero-argument data constructor.")
            return .unknown
        }
        program.allocate(file, at: name)
        let site = program.site(file, qualifier ?? name, close, "create object", origin)
        // Insert once at each constructor, without rewriting the diagnostic text itself.
        var initializer = initial.text
        let starts = ["__adaLifetimeRecord(", "__adaLifetimeList("].flatMap { prefix in
            initial.text.ranges(of: prefix).map { initial.text.index(before: $0.upperBound) }
        }
        for offset in starts.sorted(by: >) { initializer.insert(contentsOf: site, at: offset) }
        program.change(file, file.tokens[qualifier ?? name].startOffset..<file.tokens[close].endOffset, initializer)
        return .init(type: initial.type, origin: origin)
    }

    func scopedList(_ open: Int, close: Int, origin: Origin) -> Value {
        let parts = file.split((open + 1)..<close)
        let values = parts.map { part -> Value in
            let value = expression(part, into: origin)
            checkStore(value, into: origin, at: part.lowerBound)
            return value
        }
        let first = values.first?.type ?? .unknown
        let element: AdaScriptType
        if values.allSatisfy({ $0.type == first }) {
            element = first
        } else {
            element = values.allSatisfy { $0.type.isLifetimeScalar } ? .reflectedScalar : .unknown
        }
        program.allocate(file, at: open)
        let site = program.site(file, open, close, "create list", origin)
        let prefix = "__adaLifetimeRuntime.__adaLifetimeList\(site)(\(origin.limit.region)" + (parts.isEmpty ? "" : ", ")
        program.change(file, file.tokens[open].startOffset..<file.tokens[open].endOffset, prefix)
        program.change(file, file.tokens[close].startOffset..<file.tokens[close].endOffset, ")")
        return .init(type: .list(element), origin: origin)
    }

    func checkStore(_ value: Value, into origin: Origin, at index: Int, expected: AdaScriptType = .unknown) {
        require(value, at: index)
        if expected.isRegionReference, value.type != .null, !compatible(expected, value.type) {
            fail(index, "storage", "A write would change the type of nested data.", value)
            return
        }
        if expected.isLifetimeScalar, value.type.isLifetimeScalar, expected != .reflectedScalar,
            value.type != .reflectedScalar, value.type != expected {
            fail(index, "storage", "A write would change the scalar type of checked data.", value)
            return
        }
        if expected.isLifetimeScalar, value.restricted {
            fail(index, "storage", "A reference would invalidate a scalar data projection.", value)
            return
        }
        if value.type.isLifetimeScalar || value.type == .null {
            return
        }
        if !value.regional || value.limit != origin.limit {
            fail(index, "storage", "Incompatible value in @\(origin.limit.rawValue) storage.", value)
        } else if let source = value.origin {
            link(origin, source)
        }
    }

    func scopedMethod(_ receiver: Value, name: Int, arguments: [Range<Int>]) -> Value {
        guard case .list(let item) = receiver.type, let origin = receiver.origin else {
            fail(name, "unverified", "A scoped record only exposes its data fields.", receiver)
            return .unknown
        }
        if capturedOrigins.contains(origin) {
            fail(name, "mutation", "Cannot grow or shrink a captured list.", receiver)
        }
        if let currentFunction {
            program.effects.resizing[currentFunction, default: []].insert(origin)
        }
        if iterating.contains(where: { mayShareStorage($0, origin) }) {
            fail(name, "mutation", "Cannot change the size of a list during traversal.", receiver)
        }
        if let close = file.pairs[name + 1] {
            let site = program.site(file, name, close, file[name], origin)
            let open = file.tokens[name + 1]
            if !site.isEmpty {
                program.change(file, open.startOffset..<open.endOffset, site + "(")
            }
        }
        if file[name] == "push", arguments.count == 1 {
            let value = expression(arguments[0], into: origin)
            checkStore(value, into: origin, at: name, expected: item)
            program.allocate(file, at: name)
            return .init(type: .int)
        }
        if file[name] == "pop", arguments.isEmpty {
            return receiver.projecting(item)
        }
        fail(name, "unverified", "Only push(value) and pop() are available on a regional list.", receiver)
        return .unknown
    }

    func resolveSlot(_ index: Int, namespace: String? = nil) -> LifetimeSlot? {
        if namespace == nil, bindings[file[index]] != nil {
            return nil
        }
        return program.slot(file[index], in: file, owner: owner, namespace: namespace)
    }

    func readSlot(_ slot: LifetimeSlot, start: Int, end: Int) -> Value {
        program.allocate(file, at: start)
        let site = program.site(file, start, end, "read slot", slot.origin)
        program.change(file, file.tokens[start].startOffset..<file.tokens[end].endOffset, slot.getter + site + "()")
        return slot.value
    }

    func replaceSlot(_ slot: LifetimeSlot, start: Int, rhs: Range<Int>) {
        guard let last = rhs.last else {
            fail(start, "storage", "A slot requires a replacement value.")
            return
        }
        let value = expression(rhs, into: slot.origin)
        if let source = value.origin { link(slot.origin, source) }
        if value.limit != slot.origin.limit || !value.regional || !compatible(slot.type, value.type) {
            fail(start, "storage", "Replacement must have the same type and storage owner.", value)
        }
        program.allocate(file, at: start)
        let site = program.site(file, start, last, "write slot", slot.origin)
        program.change(file, file.tokens[start].startOffset..<file.tokens[rhs.lowerBound].startOffset, slot.setter + site + "(")
        let end = file.tokens[last].endOffset
        program.change(file, end..<end, ")")
    }
}
