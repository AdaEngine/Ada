/// Facts used at the boundary of a checked call. A declared type in dynamic
/// code is a claim. Only the uses that depend on the claim make it mandatory.
extension AdaScriptLifetimeAnalysis {
    typealias Key = LifetimeTarget.Key

    struct Evidence {
        let path: String
        let range: AdaScriptSourceRange
        let detail: String
    }

    struct Effects {
        var required = Set<Key>()
        var inputs: [Key: Set<Key>] = [:]
        var conflicts: [Key: [Evidence]] = [:]
        var resizing: [Key: Set<Origin>] = [:]
        var aliases: [Origin: Set<Origin>] = [:]
        var loans: [Origin: Set<Origin>] = [:]

        /// A loan can stand for several arguments across different calls.
        /// Lending two lists to the same reader never aliases their owners.
        func origins(of read: Origin) -> Set<Origin> {
            var pending = [read]
            var visited = Set<Origin>()
            var result = Set<Origin>()
            while let next = pending.popLast() {
                guard visited.insert(next).inserted else { continue }
                if next.limit == .borrow {
                    pending.append(contentsOf: loans[next] ?? [])
                } else {
                    result.formUnion(aliases[next] ?? [next])
                }
            }
            return result
        }

        mutating func invalidate(_ key: Key, at file: LifetimeFile, _ range: AdaScriptSourceRange, _ detail: String) {
            conflicts[key, default: []].append(.init(path: file.path, range: range, detail: detail))
        }
    }

    func verifyEffects() {
        var pending = Array(effects.required)
        var checked = Set<Key>()
        while let key = pending.popLast() {
            guard checked.insert(key).inserted else { continue }
            for conflict in effects.conflicts[key] ?? [] {
                guard let file = files.first(where: { $0.path == conflict.path }) else { continue }
                report(
                    file,
                    conflict.range,
                    "unverified",
                    conflict.detail,
                    "Pass a verified value and preserve its declared type until the checked use."
                )
            }
            pending.append(contentsOf: effects.inputs[key] ?? [])
        }

        verifyTraversals()
    }

    private func verifyTraversals() {
        // Aliases of a module or instance slot can be established by a different
        // entry. Track possible changes through the complete resolved call graph.
        var propagated = effects.resizing
        var callers: [Key: Set<Key>] = [:]
        for (caller, edges) in calls {
            for edge in edges { callers[edge.to, default: []].insert(caller) }
        }
        var pending = Array(propagated.keys)
        while let callee = pending.popLast() {
            guard let changes = propagated[callee] else { continue }
            for caller in callers[callee] ?? [] where !changes.isSubset(of: propagated[caller] ?? []) {
                propagated[caller, default: []].formUnion(changes)
                pending.append(caller)
            }
        }
        for edges in calls.values {
            for edge in edges where !edge.traversals.isEmpty {
                guard let changes = propagated[edge.to], !changes.isEmpty else { continue }
                for origin in edge.traversals {
                    let aliases = effects.origins(of: origin)
                    if aliases.isDisjoint(with: changes) { continue }
                    report(
                        edge.file,
                        edge.range,
                        "mutation",
                        "This call can resize '\(origin.name)' during its traversal. The data originates at \(origin.path):\(origin.range.start.line + 1).",
                        "Finish the traversal before calling a helper that pushes or pops."
                    )
                }
            }
        }
    }
}

extension LifetimeFlow {
    typealias Key = LifetimeTarget.Key

    /// The identity of a managed value is local to this analysis. The runtime
    /// keeps using its existing allocator and object representation.
    func facts(_ value: Value) -> Set<Key> {
        var keys = value.evidence
        if let key = value.managed {
            for alias in managedAliases[key] ?? [key] {
                keys.insert(alias)
                keys.formUnion(receiverCalls[alias] ?? [])
            }
        }
        return keys
    }

    func require(_ value: Value, at index: Int) {
        program.effects.required.formUnion(facts(value))
        if let key = value.managed, !(managedAliases[key] ?? [key]).isDisjoint(with: changedShapes) {
            fail(index, "unverified", "A write changed the element type before this checked use.", value)
        }
    }

    func establish(
        _ key: Key,
        expected: AdaScriptType,
        actual: Value,
        at index: Int,
        in declaration: LifetimeFile
    ) {
        let expected = expected.resolvingAliases(in: declaration.document)
        let type = actual.type.resolvingAliases(in: file.document)
        let verifiedScalar = expected.isLifetimeScalar && type == .reflectedScalar
        let changed = actual.managed.map { !(managedAliases[$0] ?? [$0]).isDisjoint(with: changedShapes) } ?? false
        if changed || !(compatible(expected, type) || verifiedScalar) {
            program.effects.invalidate(
                key,
                at: file,
                file.tokens[index].range,
                "This use cannot establish the declared type '\(expected.displayName)' for a checked call."
            )
        }
        program.effects.inputs[key, default: []].formUnion(facts(actual))
    }

    func invalidateShape(_ key: Key, at index: Int) {
        changedShapes.insert(key)
        // Writes to an implicit receiver or an ordinary global remain visible
        // outside this body. Local writes only affect subsequent checked uses.
        for alias in managedAliases[key] ?? [key] where alias.receiver || globalValues.contains(alias) {
            program.effects.invalidate(
                alias,
                at: file,
                file.tokens[index].range,
                "This write can invalidate the type of data used by a loan."
            )
        }
    }

    func inherited(_ value: Value, from binding: AdaScriptParsedBinding, in source: LifetimeFile, instance: Bool) -> Value {
        var value = value
        if instance {
            if let receiver = bindings["self"]?.managed { value.managed = receiver }
        } else {
            let key = Key(path: source.path, start: binding.syntax.range.start)
            globalValues.insert(key)
            value.managed = key
        }
        return value
    }
}
