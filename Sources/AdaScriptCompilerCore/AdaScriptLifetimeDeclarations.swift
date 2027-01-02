import Foundation

extension LifetimeValue.Limit {
    var region: Int { self == .frame ? 1 : 2 }
}

struct LifetimeSlot {
    let index: Int
    let type: AdaScriptType
    let origin: LifetimeValue.Origin
    let owner: String?
    var value: LifetimeValue { .init(type: type, origin: origin) }
    var getter: String { "adaLifetimeRead\(index)" }
    var setter: String { "adaLifetimeWrite\(index)" }

    /// The first access is the initialization boundary, including a replacement
    /// that is the first operation performed by an author.
    func accessors(initial: String) -> String {
        let scope = origin.limit
        let key = "\(scope.region), \(index), " + (owner == nil ? "null" : "self")
        return """
            func \(getter)() { if (__adaLifetimeRuntime.__adaLifetimeHas(\(key))) { return __adaLifetimeRuntime.__adaLifetimeGet(\(key)); }
            return __adaLifetimeRuntime.__adaLifetimeSet(\(key), \(initial)); }
            func \(setter)(item) { \(getter)(); return __adaLifetimeRuntime.__adaLifetimeSet(\(key), item); }
            """.replacingOccurrences(of: "\n", with: " ")
    }
}

extension AdaScriptLifetimeAnalysis {
    typealias Limit = LifetimeValue.Limit
    typealias Origin = LifetimeValue.Origin
    typealias Initializer = (type: AdaScriptType, text: String)

    /// Only a literal with no elements needs context to infer its item type.
    /// A heterogeneous list must never acquire a narrower type by annotation.
    func checkedType(_ actual: AdaScriptType, declared: AdaScriptType?, range: Range<Int>, file: LifetimeFile) -> AdaScriptType {
        guard let declared = declared?.resolvingAliases(in: file.document), declared != actual,
            let index = range.first
        else { return actual }
        if case .list(let expected) = declared, case .list(let item) = actual,
            file[index] == "[", let end = file.pairs[index], end == range.upperBound - 1 {
            for entry in file.split((index + 1)..<end) {
                _ = checkedType(item, declared: expected, range: entry, file: file)
            }
            return declared
        }
        if actual == .null, declared.isRegionReference {
            return declared
        }
        storageFailure(
            file,
            file.tokens[index].range,
            "The initializer does not establish a safe '\(declared.displayName)' value."
        )
        return actual
    }

    func storage(_ annotations: [AdaScriptAnnotationSyntax]) -> AdaScriptAnnotationSyntax? {
        annotations.first { $0.name == "frame" || $0.name == "scene" }
    }

    func storageFailure(_ file: LifetimeFile, _ range: AdaScriptSourceRange, _ operation: String) {
        report(file, range, "storage", operation, "Use a fresh data class or list in the same live region.")
    }

    func collectStorage() {
        for file in files {
            for type in file.document.types {
                if let marker = storage(type.syntax.annotations), let limit = Limit(rawValue: marker.name) {
                    claim(marker, in: file)
                    change(file, marker.offsets, "")
                    _ = record(type, in: file, limit: limit, stack: [])
                }
                for member in type.bindings { collectSlot(member, in: file, owner: type) }
            }
            for global in file.document.bindings { collectSlot(global, in: file, owner: nil) }
        }
        // A fresh object during module initialization has no frame or scene.
        for file in files {
            let ordinaryTypes = file.document.types.filter { storage($0.syntax.annotations) == nil }
            let unscoped = file.document.bindings.map { (nil as String?, $0) }
                + ordinaryTypes.flatMap { type in type.bindings.map { (Optional(type.syntax.name), $0) } }
            for binding in file.document.bindings + file.document.types.flatMap(\.bindings)
            where storage(binding.syntax.annotations) == nil {
                _ = declaredType(
                    after: binding.declarationTokens.lowerBound + 1,
                    before: binding.declarationTokens.upperBound,
                    in: file
                )
            }
            for (owner, binding) in unscoped where storage(binding.syntax.annotations) == nil {
                guard let range = binding.initializerRange else { continue }
                // A stored initializer may extract a constructor or function without
                // calling it. Apply the same reference rules as in a local binding.
                let flow = LifetimeFlow(program: self, file: file, owner: owner)
                let value = flow.expression(range)
                if value.restricted {
                    storageFailure(file, binding.syntax.range, "Cannot retain checked data in an ordinary initializer.")
                }
                for index in range {
                    if file[index + 1] == ".", let (source, type) = type(file[index + 2], from: file, namespace: file[index]),
                        storage(type.syntax.annotations) != nil {
                        storageFailure(
                            file,
                            file.tokens[index + 2].range,
                            "Scoped type from \(source.path) is unavailable in this initializer."
                        )
                    }
                    if slot(file[index], in: file, owner: nil) != nil
                        || (file[index + 1] == "(" && regionOfClass(file[index], in: file) != nil) {
                        storageFailure(file, file.tokens[index].range, "Scoped storage is unavailable in this initializer.")
                    }
                }
            }
        }
    }

    // Both Gravity parsers accept one runtime type name. Keep the complete
    // element type through checking and lower its spelling only for execution.
    func declaredType(after name: Int, before end: Int, in file: LifetimeFile) -> AdaScriptType? {
        guard name + 2 < end, file[name + 1] == ":" else {
            return nil
        }
        let parser = AdaScriptSyntaxParser(tokens: file.tokens, path: file.path)
        guard let parsed = parser.parseTypeReference(at: name + 2, upperBound: end) else {
            return nil
        }
        if case .list = parsed.value {
            change(file, file.tokens[name + 2].startOffset..<file.tokens[parsed.nextIndex - 1].endOffset, "List")
        }
        return parsed.value
    }

    func claim(_ marker: AdaScriptAnnotationSyntax, in file: LifetimeFile) {
        claimed[file.path, default: []].insert(marker.offsets.lowerBound)
        if let index = file.indices[marker.range.start], file[index + 2] == "(" {
            storageFailure(file, marker.range, "@\(marker.name) takes no arguments.")
        }
    }

    func unclaimed() {
        for file in files {
            for marker in file.document.syntax.annotations where marker.name == "frame" || marker.name == "scene" {
                if claimed[file.path]?.contains(marker.offsets.lowerBound) != true {
                    storageFailure(file, marker.range, "Misplaced or duplicate @\(marker.name).")
                }
            }
        }
    }

    func regionOfClass(_ name: String, in file: LifetimeFile) -> Limit? {
        guard let (_, declaration) = type(name, from: file), let marker = storage(declaration.syntax.annotations) else {
            return nil
        }
        return Limit(rawValue: marker.name)
    }

    func slot(_ name: String, in file: LifetimeFile, owner: String?, namespace: String? = nil) -> LifetimeSlot? {
        if let owner, namespace == nil, let member = slots[file.path + ":" + owner + ":" + name] {
            return member
        }
        let binding = imported(name, from: file, namespace: namespace)
        if namespace != nil, binding == nil {
            return nil
        }
        let (source, key) = binding ?? (file, name)
        return slots[source.path + "::" + key]
    }

    private func collectSlot(_ declaration: AdaScriptParsedBinding, in file: LifetimeFile, owner: AdaScriptParsedType?) {
        let binding = declaration.syntax
        guard let marker = storage(binding.annotations), let limit = Limit(rawValue: marker.name) else {
            return
        }
        claim(marker, in: file)
        let allowed = owner?.syntax.annotations.contains { $0.name == "system" || $0.name == "scriptable" } ?? true
        let modifiers = binding.annotations.filter { !["contracts", "strict"].contains($0.name) }
        guard allowed, !binding.isStatic, !binding.isConstant, modifiers.count == 1,
            let range = declaration.initializerRange, file.split(range).count == 1,
            let initializer = constant(range, in: file, limit: limit, stack: []),
            initializer.type.isRegionReference, let end = declaration.declarationTokens.last
        else {
            storageFailure(file, marker.range, "Invalid @\(marker.name) slot '\(binding.name)'.")
            return
        }
        let key = file.path + ":" + (owner?.syntax.name ?? "") + ":" + binding.name
        let origin = Origin(limit: limit, name: binding.name, path: file.path, range: marker.range)
        let actual = checkedType(initializer.type, declared: binding.declaredType, range: range, file: file)
        let slot = LifetimeSlot(index: slots.count + 1, type: actual, origin: origin, owner: owner?.syntax.name)
        slots[key] = slot
        let last = file[end + 1] == ";" ? end + 1 : end
        let span = marker.offsets.lowerBound..<file.tokens[last].endOffset
        change(file, span, slot.accessors(initial: initializer.text))
    }

    /// Slot and field defaults must be a closed graph of literals. Keep a
    /// construction stack to reject recursion before publishing the first slot.
    private func constant(_ range: Range<Int>, in file: LifetimeFile, limit: Limit, stack: [String]) -> Initializer? {
        guard let start = range.first, let last = range.last, stack.count < 64 else {
            return nil
        }
        if file[start] == "[", file.pairs[start] == last {
            let parts = file.split((start + 1)..<last)
            let values = parts.compactMap { constant($0, in: file, limit: limit, stack: stack) }
            guard values.count == parts.count else {
                return nil
            }
            let item = values.first?.type ?? .unknown
            let type = values.allSatisfy { $0.type == item } ? item : .unknown
            let arguments = [String(limit.region)] + values.map(\.text)
            return (.list(type), "__adaLifetimeRuntime.__adaLifetimeList(" + arguments.joined(separator: ", ") + ")")
        }
        if range.count == 5, file[start + 1] == ".", file[start + 3] == "(", file[last] == ")",
            let (source, type) = type(file[start + 2], from: file, namespace: file[start]) {
            return record(type, in: source, limit: limit, stack: stack)
        }
        if range.count == 3, file[start + 1] == "(", file[last] == ")", let (source, type) = type(file[start], from: file) {
            return record(type, in: source, limit: limit, stack: stack)
        }
        if range.count == 1 || (range.count == 2 && file[start] == "-"), file.tokens[last].kind == .number {
            return (file[last].contains(".") ? .float : .int, (range.count == 2 ? "-" : "") + file[last])
        }
        guard range.count == 1 else {
            return nil
        }
        if ["true", "false"].contains(file[start]) {
            return (.bool, file[start])
        }
        if file[start] == "null" {
            return (.null, "null")
        }
        return nil
    }

    func record(_ type: AdaScriptParsedType, in file: LifetimeFile, limit: Limit, stack: [String]) -> Initializer? {
        let syntax = type.syntax
        let key = file.path + ":" + syntax.name
        let fixed = storage(syntax.annotations)
        guard syntax.kind == .class, let index = file.indices[syntax.range.start], file[index + 2] == "{",
            syntax.functions.isEmpty, syntax.annotations.allSatisfy({ [limit.rawValue, "contracts", "strict"].contains($0.name) }),
            fixed == nil || fixed?.name == limit.rawValue, !stack.contains(key), stack.count < 64
        else {
            storageFailure(file, syntax.range, "Ineligible or conflicting class '\(syntax.name)' in @\(limit.rawValue).")
            return nil
        }
        var values: [String] = []
        for field in type.bindings {
            guard field.syntax.annotations.isEmpty, !field.syntax.isStatic, !field.syntax.isConstant,
                let range = field.initializerRange, let value = constant(range, in: file, limit: limit, stack: stack + [key])
            else {
                storageFailure(file, field.syntax.range, "Unsupported field '\(field.syntax.name)' in '\(syntax.name)'.")
                return nil
            }
            _ = checkedType(value.type, declared: field.syntax.declaredType, range: range, file: file)
            values.append(value.text)
        }
        let layout = ([syntax.name] + type.bindings.map(\.syntax.name)).joined(separator: "|")
        let arguments = [String(limit.region), "\"\(layout)\""] + values
        return (.named(syntax.name), "__adaLifetimeRuntime.__adaLifetimeRecord(" + arguments.joined(separator: ", ") + ")")
    }
}

extension AdaScriptType {
    var isRegionReference: Bool {
        switch self {
        case .list, .named: true
        default: false
        }
    }
}
