struct LifetimeTarget {
    let path: String
    let function: AdaScriptFunctionSyntax

    struct Key: Hashable {
        let path: String
        let start: AdaScriptSourcePosition
        var receiver = false
    }

    var key: Key { Key(path: path, start: function.range.start) }
    var qualified: Bool { function.parameters.contains { $0.lifetime != nil } }
}

extension AdaScriptLifetimeAnalysis {
    struct Call {
        let to: LifetimeTarget.Key
        let file: LifetimeFile
        let range: AdaScriptSourceRange
        var traversals: [Origin] = []
    }

    /// Check the full call graph after walking every file. An incomplete
    /// recursive summary cannot establish a synchronous forwarding chain.
    func checkForwarding() {
        for (start, edges) in calls where qualifiedFunctions.contains(start) {
            for edge in edges {
                var visited = Set<LifetimeTarget.Key>()
                var pending = [edge.to]
                while let current = pending.popLast() {
                    if current == start {
                        report(
                            edge.file,
                            edge.range,
                            "unverified",
                            "Recursive lifetime forwarding cannot be verified.",
                            "Finish the borrowed operation before recursing with a detached scalar."
                        )
                        break
                    }
                    guard visited.insert(current).inserted else { continue }
                    for next in calls[current] ?? [] { pending.append(next.to) }
                }
            }
        }
    }
    // A module initializer has no active world, even when the first use of a
    // slot is several calls away. Propagate this effect backwards once.
    func checkModuleInitializers() {
        guard !allocations.isEmpty else {
            return
        }
        var users: [LifetimeTarget.Key: Set<LifetimeTarget.Key>] = [:]
        for (caller, edges) in calls {
            for edge in edges { users[edge.to, default: []].insert(caller) }
        }
        var scoped = Set<LifetimeTarget.Key>()
        for file in files {
            guard let offsets = allocations[file.path] else { continue }
            for (_, function) in file.functions {
                guard let body = function.bodyRange,
                    body.contains(where: {
                        offsets.contains(file.tokens[$0].startOffset)
                    })
                else { continue }
                scoped.insert(.init(path: file.path, start: function.syntax.range.start))
            }
        }
        var pending = Array(scoped)
        while let function = pending.popLast() {
            for caller in users[function] ?? [] where scoped.insert(caller).inserted {
                pending.append(caller)
            }
        }
        for file in files {
            let flow = LifetimeFlow(program: self, file: file, owner: nil)
            for binding in file.document.bindings where storage(binding.syntax.annotations) == nil {
                guard let range = binding.initializerRange else { continue }
                for index in range where file[index + 1] == "(" {
                    let receiver = file[index - 1] == "." ? flow.lookup(file[index - 2]) : nil
                    if let target = flow.resolve(index, receiver: receiver), scoped.contains(target.key) {
                        storageFailure(file, file.tokens[index].range, "Scoped data is unavailable during module initialization.")
                    }
                }
            }
        }
    }
}

extension LifetimeFlow {
    /// A declaration with special calling rules must be resolved at its call.
    /// No indirect value may shed a class or parameter qualification.
    func verifyReference(_ index: Int, on receiver: Value? = nil) {
        let name = file[index]
        if receiver == nil, bindings[name] != nil {
            return
        }
        if receiver != nil, index >= 2, file[index - 1] == ".", bindings[file[index - 2]] == nil,
            let (_, type) = program.type(name, from: file, namespace: file[index - 2]),
            program.storage(type.syntax.annotations) != nil {
            fail(
                index,
                "unverified",
                "Cannot extract regional constructor '\(name)'.",
                hint: "Construct a fresh instance directly."
            )
            return
        }
        if receiver == nil, program.regionOfClass(name, in: file) != nil {
            fail(
                index,
                "unverified",
                "Cannot extract regional constructor '\(name)'.",
                hint: "Construct a fresh instance directly."
            )
        } else if resolve(index, receiver: receiver)?.qualified == true {
            fail(index, "unverified", "Cannot take a function value for checked declaration '\(name)'.")
        }
    }

    func verifyHiddenUse(_ index: Int) {
        let token = file.tokens[index]
        switch token.kind {
        case .identifier:
            if ["_args", "_func", "_fiber"].contains(token.text), checkingLifetime {
                fail(index, "unverified", "Implicit arguments, functions and fibers can retain the current call.")
            }
        case .string where token.text.contains("\\("):
            // Gravity parses interpolation into executable expressions later.
            // A hidden reference cannot be checked by the ordinary expression walk.
            var lexer = AdaScriptAnalysisLexer(source: String(token.text.dropFirst().dropLast()))
            for embedded in lexer.lex() where embedded.kind == .identifier {
                let name = embedded.text
                let value = lookup(name)
                if value.restricted || program.regionOfClass(name, in: file) != nil || name.hasPrefix("__adaLifetime")
                    || name.hasPrefix("adaLifetime") || (checkingLifetime && ["_args", "_func", "self"].contains(name)) {
                    fail(
                        index,
                        "unverified",
                        "Cannot check '\(name)' inside interpolation.",
                        value,
                        hint: "Copy a scalar into a separate local before interpolating it."
                    )
                    break
                }
            }
        default: break
        }
    }

    var checkingLifetime: Bool {
        callbackResult != nil || !parameters.isEmpty || bindings.values.contains(where: \.restricted)
    }
}

extension LifetimeFlow {
    func link(_ lhs: Origin, _ rhs: Origin) {
        Self.unite(lhs, rhs, in: &possibleAliases)
        Self.unite(lhs, rhs, in: &program.effects.aliases)
    }

    func linkManaged(_ lhs: LifetimeTarget.Key, _ rhs: LifetimeTarget.Key) {
        Self.unite(lhs, rhs, in: &managedAliases)
    }

    private static func unite<Key: Hashable>(_ lhs: Key, _ rhs: Key, in aliases: inout [Key: Set<Key>]) {
        guard lhs != rhs else {
            return
        }
        var group = aliases[lhs] ?? [lhs]
        group.formUnion(aliases[rhs] ?? [rhs])
        for key in group { aliases[key] = group }
    }

    func mayShareStorage(_ lhs: Origin, _ rhs: Origin) -> Bool {
        lhs == rhs || possibleAliases[lhs]?.contains(rhs) == true
    }
}
