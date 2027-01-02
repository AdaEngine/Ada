extension LifetimeFlow {
    func resolve(_ index: Int, receiver: Value?) -> LifetimeTarget? {
        let name = file[index]
        if let receiver {
            if case .named(let type) = receiver.type,
                let (source, declaration) = program.type(type, from: file) {
                return declaration.functions.first { $0.syntax.name == name }.map { .init(path: source.path, function: $0.syntax) }
            }
            if index >= 2, bindings[file[index - 2]] == nil,
                let (source, key) = program.imported(name, from: file, namespace: file[index - 2]) {
                return source.document.functions.first { $0.syntax.name == key }.map { .init(path: source.path, function: $0.syntax) }
            }
            return nil
        }
        guard bindings[name] == nil else {
            return nil
        }
        if let owner, let (_, type) = program.type(owner, from: file),
            let method = type.functions.first(where: { $0.syntax.name == name }) {
            return .init(path: file.path, function: method.syntax)
        }
        let (source, key) = program.imported(name, from: file) ?? (file, name)
        return source.document.functions.first { $0.syntax.name == key }.map { .init(path: source.path, function: $0.syntax) }
    }

    func call(_ index: Int, arguments: [Range<Int>], receiver: Value?) -> Value {
        let name = file[index]
        if receiver == nil, let local = bindings[name], local.limit == .noescape,
            case let .viewBuilder(parameters, result) = local.type {
            let actual = arguments.map { expression($0) }
            for (index, value) in zip(arguments, actual) { require(value, at: index.lowerBound) }
            if actual.map(\.type) != parameters || actual.contains(where: \.restricted) {
                fail(index, "signature", "Mismatched invocation of '\(name)'.", local)
            }
            return .init(type: result)
        }
        if let receiver, receiver.regional {
            return scopedMethod(receiver, name: index, arguments: arguments)
        }
        if let receiver, receiver.restricted {
            if ["push", "pop", "remove", "append", "set", "clear"].contains(name), receiver.limit == .borrow {
                fail(index, "mutation", "Cannot call '\(name)' through a loan.", receiver)
            } else {
                fail(index, "unverified", "Unchecked receiver for '\(name)'.", receiver)
            }
        }
        let resolved = resolve(index, receiver: receiver)
        if let source = currentFunction, let resolved {
            program.calls[source, default: []].append(
                .init(
                    to: resolved.key,
                    file: file,
                    range: file.tokens[index].range,
                    traversals: iterating
                )
            )
            if let key = receiver?.managed {
                let effect = Key(path: resolved.path, start: resolved.function.range.start, receiver: true)
                receiverCalls[key, default: []].insert(effect)
            }
        } else if resolved == nil, !iterating.isEmpty, receiver == nil, bindings[name] != nil {
            fail(index, "unverified", "An indirect callback could resize the list being traversed.")
        }
        if resolved == nil, receiver?.type == .unknown || receiver?.type == .any,
            program.qualifiedNames.contains(name) {
            fail(index, "unverified", "Dynamic dispatch cannot establish the lifetime contract of '\(name)'.")
        }
        let target = resolved?.function
        if let target, target.parameters.contains(where: { $0.lifetime != nil }),
            let suspension = arguments.lazy.compactMap({ part in part.first { self.file[$0] == "await" } }).first {
            fail(
                suspension,
                "escape",
                "Cannot suspend while preparing a checked call.",
                hint: "Await the ordinary argument first, then prepare the loan or callback."
            )
        }
        if let target, target.parameters.contains(where: { $0.lifetime != nil }),
            arguments.count > target.parameters.count || arguments.count < target.parameters.filter({ !$0.hasDefaultValue }).count {
            fail(index, "signature", "Incorrect argument count for '\(name)'.")
        }
        for (offset, argument) in arguments.enumerated() {
            let parameter = target.flatMap { $0.parameters.indices.contains(offset) ? $0.parameters[offset] : nil }
            if parameter?.lifetime == .noescape,
                case let .viewBuilder(parameters, result) = parameter?.declaredType {
                checkCallback(argument, parameters: parameters, result: result)
                continue
            }
            let value = expression(argument)
            if let receiver, case .list(let item) = receiver.type, let key = receiver.managed,
                ["push", "append", "insert"].contains(name), offset == arguments.count - 1,
                !compatible(item, value.type) {
                invalidateShape(key, at: index)
            }
            let declaringFile = program.files.first { $0.path == resolved?.path } ?? file
            if let parameter, let expected = parameter.declaredType, parameter.lifetime == nil {
                let key = Key(path: declaringFile.path, start: parameter.range.start)
                establish(key, expected: expected, actual: value, at: argument.lowerBound, in: declaringFile)
            }
            if parameter?.lifetime == .borrow {
                require(value, at: argument.lowerBound)
                if let parameter, let source = value.origin {
                    let loan = Origin(
                        limit: .borrow,
                        name: parameter.name,
                        path: declaringFile.path,
                        range: parameter.lifetimeRange ?? parameter.range
                    )
                    program.effects.loans[loan, default: []].insert(source)
                }
                guard let type = parameter?.declaredType?.resolvingAliases(in: declaringFile.document),
                    compatible(type, value.type.resolvingAliases(in: file.document)), value.limit != .noescape
                else {
                    fail(argument.lowerBound, "signature", "Incompatible loan passed to '\(name)'.", value)
                    continue
                }
            } else if value.restricted {
                fail(
                    argument.lowerBound,
                    target == nil ? "unverified" : "escape",
                    "Passing a restricted reference to '\(name)' could retain it.",
                    value
                )
            } else if let identity = value.managed {
                if let key = receiver?.managed, case .list = receiver?.type, ["push", "append", "insert"].contains(name) {
                    linkManaged(key, identity)
                } else {
                    // Passing an ordinary mutable object to an unchecked parameter
                    // invalidates any later loan that relies on its inferred shape.
                    invalidateShape(identity, at: argument.lowerBound)
                }
            }
        }
        if receiver == nil, let (_, type) = program.type(name, from: file) {
            return .init(type: .named(type.syntax.name))
        }
        return .init(type: target?.returnType ?? .unknown, evidence: resolved.map { [$0.key] } ?? [])
    }

    func compatible(_ expected: AdaScriptType, _ actual: AdaScriptType) -> Bool {
        if case .list(let expectedItem) = expected, case .list(let actualItem) = actual {
            return expectedItem == .unknown || (actualItem != .unknown && compatible(expectedItem, actualItem))
        }
        return expected == actual
    }

    private func checkCallback(_ range: Range<Int>, parameters: [AdaScriptType], result: AdaScriptType) {
        guard let index = range.first else {
            return
        }
        let expected = AdaScriptType.viewBuilder(parameters: parameters, result: result)
        if range.count == 1, let value = bindings[file[index]], value.limit == .noescape, value.type == expected {
            return
        }
        if range.count == 1 || (range.count == 3 && file[index + 1] == "." && bindings[file[index]] == nil) {
            let target = range.count == 1 ? resolve(index, receiver: nil) : resolve(index + 2, receiver: .unknown)
            if let target, let source = program.files.first(where: { $0.path == target.path }),
                let function = source.document.functions.first(where: { $0.syntax.range == target.function.range })?.syntax,
                !function.isAsync, function.returnType == result,
                function.parameters.map(\.declaredType) == parameters.map(Optional.some),
                function.parameters.allSatisfy({ $0.lifetime == nil && !$0.hasDefaultValue }) {
                program.directCallbacks.insert(target.key)
                if let caller = currentFunction {
                    program.calls[caller, default: []].append(
                        .init(
                            to: target.key,
                            file: file,
                            range: file.tokens[index].range,
                            traversals: iterating
                        )
                    )
                }
                return
            }
        }
        guard file[index] == "func", file[index + 1] == "(", let end = file.pairs[index + 1],
            file[end + 1] == "{", let close = file.pairs[end + 1], close == range.upperBound - 1
        else {
            fail(index, "signature", "Expected an immediate callback of type \(expected.displayName).")
            return
        }
        let names = file.split((index + 2)..<end)
        if let suspension = ((end + 2)..<close).first(where: { file[$0] == "await" }) {
            fail(suspension, "escape", "An immediate callback cannot suspend.", hint: "Complete the callback before awaiting.")
        }
        guard names.count == parameters.count, names.allSatisfy({ !$0.isEmpty }),
            Set(names.map { file[$0.lowerBound] }).count == names.count
        else {
            fail(index, "signature", "Incorrect parameter list for \(expected.displayName).")
            return
        }
        let body = LifetimeFlow(program: program, file: file, owner: owner)
        body.bindings = bindings
        body.captured = Set(bindings.keys)
        body.capturedOrigins = Set(bindings.values.compactMap(\.origin))
        body.changedShapes = changedShapes
        body.managedAliases = managedAliases
        body.globalValues = globalValues
        body.receiverCalls = receiverCalls
        body.parameters = self.parameters
        body.iterating = iterating
        body.possibleAliases = possibleAliases
        body.callbackResult = result
        body.currentFunction = currentFunction
        body.outerRowBindings = outerRowBindings
        body.erased = erased
        for (name, type) in zip(names, parameters) {
            let parameter = file[name.lowerBound]
            if name.count > 1,
                name.count != 3 || file[name.lowerBound + 1] != ":" || AdaScriptType(spelling: file[name.lowerBound + 2]) != type {
                fail(name.lowerBound, "signature", "Incorrect callback parameter type.")
            }
            body.bindings[parameter] = .init(type: type)
            body.captured.remove(parameter)
            body.parameters.remove(parameter)
        }
        body.statements((end + 2)..<close)
        changedShapes.formUnion(body.changedShapes)
        managedAliases = body.managedAliases
        receiverCalls = body.receiverCalls
        escapingCaptures.formUnion(body.escapingCaptures)
        if !body.didReturn, result != .void { fail(index, "signature", "Callback must return \(result.displayName).") }
    }
}
