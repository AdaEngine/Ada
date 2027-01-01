/// Parsed structural instructions. Expression tokens keep their source locations for the VM compiler.
public struct AdaScriptViewProgram: Sendable {
    static let maximumDepth = 128
    public typealias Expression = [AdaScriptAnalysisToken]

    public struct Argument: Sendable {
        public let label: String?
        public let value: Expression
    }

    public struct Block: Sendable {
        public let label: String?
        public let parameters: [String]
        public let instructions: [Instruction]
    }

    public struct Call: Sendable {
        public let symbol: AdaScriptAnalysisToken
        public let isReference: Bool
        public let arguments: [Argument]
        public let blocks: [Block]
    }

    public enum Instruction: Sendable {
        case call(Call, modifiers: [Call])
        case branch(Expression, then: [Self], otherwise: [Self])
        case loop(String, collection: Expression, body: [Self])
        case local(String, Expression)
        case assignment(Expression, Expression)
    }

    public let schema: AdaScriptViewSchema
    public let inputs: [AdaScriptBindingSyntax]
    public let initializers: [String: Expression]
    public let body: [Instruction]

    /// Keep diagnostic locations intact when compiling the gameplay half of a mixed module.
    public static func gameplaySources(
        _ sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()
    ) throws -> [AdaScriptCompilerSource] {
        let sources = try AdaScriptConditionalCompilation(sources: sources, context: context).sources
        var containsViews = false
        let projected = sources.map { source in
            guard source.source.contains("View"), source.source.contains("struct") else {
                return source
            }
            let document = AdaScriptSyntaxParser(source: source.source, path: source.path).parse()
            let views = document.types.filter(\.conformsToView)
            guard !views.isEmpty else {
                return source
            }
            containsViews = true
            var characters = Array(source.source)
            for view in views {
                for index in view.offsets where !characters[index].isNewline {
                    characters[index] = " "
                }
            }
            return AdaScriptCompilerSource(path: source.path, source: String(characters))
        }
        if containsViews { _ = try parse(sources) }
        return projected
    }

    public static func parse(
        _ sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()
    ) throws -> [Self] {
        let sources = try AdaScriptConditionalCompilation(sources: sources, context: context).sources
        var views: [Self] = []
        var names = Set<String>()
        for source in sources.sorted(by: { $0.path < $1.path }) {
            let document = AdaScriptSyntaxParser(source: source.source, path: source.path).parse()
            if document.types.contains(where: \.conformsToView), AdaScriptAvailabilityAnalysis.hasAPIConditions(source.source),
               let error = AdaScriptAvailabilityFile(document).issues.first {
                throw error
            }
            for type in document.types where type.conformsToView {
                let name = type.syntax.name
                let line = type.syntax.range.start.line + 1
                guard names.insert(name).inserted else { throw AdaScriptSchemaError.duplicateName(name) }
                guard let range = type.viewBodyRange else {
                    let duplicate = type.viewBodyRanges.dropFirst().first
                    let location = duplicate.map { document.tokens[$0.lowerBound - 1].range.start.line + 1 } ?? line
                    throw AdaScriptViewBuilderError(path: source.path, line: location, message: "Expected exactly one 'var body: some View' in \(name)")
                }
                let inputs = type.syntax.bindings.filter { !$0.isStatic }
                var labels = Set<String>()
                for input in inputs {
                    guard labels.insert(input.name).inserted else {
                        throw AdaScriptViewBuilderError(path: source.path, line: input.range.start.line + 1, message: "Duplicate input \(input.name)")
                    }
                    guard input.annotations.contains(where: { $0.name == "ViewBuilder" }) else { continue }
                    guard case .viewBuilder = input.declaredType else {
                        throw AdaScriptViewBuilderError(path: source.path, line: input.range.start.line + 1, message: "Expected a builder function type")
                    }
                }
                var parser = ViewInstructionParser(path: source.path, tokens: document.tokens, cursor: range.lowerBound, end: range.upperBound)
                let body = try parser.instructions(depth: 0)
                guard parser.cursor == range.upperBound else { throw parser.error("Unexpected block end") }
                views.append(Self(
                    schema: .init(
                        className: name,
                        id: name,
                        isIDExplicit: false,
                        isPreviewable: !inputs.contains { field in field.annotations.contains { $0.name == "ViewBuilder" } },
                        isTitleExplicit: false,
                        line: line,
                        sourcePath: source.path,
                        title: name
                    ),
                    inputs: inputs,
                    initializers: Dictionary(uniqueKeysWithValues: type.bindings.compactMap { binding -> (String, Expression)? in
                        guard !binding.syntax.isStatic, let range = binding.initializerRange else {
                            return nil
                        }
                        return (binding.syntax.name, Array(document.tokens[range]))
                    }),
                    body: body
                ))
            }
        }
        try validateCalls(views)
        return views
    }

    private static func validateCalls(_ views: [Self]) throws {
        let catalog = Dictionary(uniqueKeysWithValues: views.map { ($0.schema.id, $0) })
        var active = Set<String>()
        var heights: [String: Int] = [:]
        func visit(_ view: Self, depth: Int) throws -> Int {
            let id = view.schema.id
            guard depth + (heights[id] ?? 1) <= maximumDepth, active.insert(id).inserted else {
                throw AdaScriptViewBuilderError(path: view.schema.sourcePath, line: view.schema.line, message: "Recursive or oversized view expansion at \(id)")
            }
            defer { active.remove(id) }
            if let height = heights[id] {
                return height
            }
            var height = 1
            var pending = view.body
            while let instruction = pending.popLast() {
                switch instruction {
                case let .branch(_, first, second):
                    pending += first
                    pending += second
                case let .loop(_, _, body): pending += body
                case .local, .assignment: break
                case let .call(call, modifiers):
                    for invocation in [call] + modifiers {
                        for block in invocation.blocks { pending += block.instructions }
                    }
                    let name = call.symbol.text
                    func failure(_ text: String) -> AdaScriptViewBuilderError {
                        .init(path: view.schema.sourcePath, line: call.symbol.range.start.line + 1, message: text)
                    }
                    if let input = view.inputs.first(where: { $0.name == name }), case let .viewBuilder(types, _) = input.declaredType {
                        guard call.arguments.count == types.count, call.blocks.isEmpty else { throw failure("Invalid builder call \(name)") }
                    } else if call.isCollection {
                        guard (1...2).contains(call.arguments.count), call.arguments[0].label == nil,
                            call.blocks.count == 1, call.blocks[0].parameters.count == 1 else {
                            throw failure("Expected a collection and one row parameter in \(name)")
                        }
                        if call.arguments.count == 2 {
                            let key = call.arguments[1]
                            guard key.label == "id", key.value.count == 3, key.value[0].text == "\\",
                                key.value[1].text == ".", key.value[2].kind == .identifier else {
                                throw failure("Expected a member key path for id")
                            }
                        }
                    } else if let target = catalog[name] {
                        try target.validateArguments(call.arguments, failure: failure)
                        let slots = target.inputs.filter { if case .viewBuilder = $0.declaredType { true } else { false } }
                        guard slots.count == call.blocks.count else { throw failure("Missing or unexpected builder in \(name)") }
                        for (slot, block) in zip(slots, call.blocks) {
                            guard case let .viewBuilder(parameters, _) = slot.declaredType,
                                block.label == nil || block.label == slot.name, parameters.count == block.parameters.count else {
                                throw failure("Invalid builder '\(slot.name)' in \(name)")
                            }
                        }
                        height = max(height, try visit(target, depth: depth + 1) + 1)
                    } else {
                        try AdaScriptNativeSignature.signature(name, modifier: false)?.validate(call, path: view.schema.sourcePath)
                    }
                    for modifier in modifiers {
                        try AdaScriptNativeSignature.signature(modifier.symbol.text, modifier: true)?.validate(modifier, path: view.schema.sourcePath)
                    }
                }
            }
            heights[id] = height
            return height
        }
        for view in views { _ = try visit(view, depth: 0) }
    }

    private func validateArguments(_ arguments: [Argument], failure: (String) -> AdaScriptViewBuilderError) throws {
        var index = 0
        for input in inputs {
            if case .viewBuilder = input.declaredType { continue }
            if input.annotations.contains(where: { ["State", "state", "res", "resource", "component", "Environment"].contains($0.name) }) { continue }
            guard index < arguments.count, arguments[index].label == input.name else {
                if initializers[input.name] != nil { continue }
                throw failure("Expected argument '\(input.name)' in \(schema.id)")
            }
            let value = arguments[index].value
            if let expected = input.declaredType, let actual = Self.literalType(value), !expected.accepts(actual) {
                throw failure("Expected \(expected.displayName) for '\(input.name)', got \(actual.displayName)")
            }
            index += 1
        }
        guard index == arguments.count else { throw failure("Unexpected argument in \(schema.id)") }
    }

    public static func literalType(_ expression: Expression) -> AdaScriptType? {
        guard expression.count == 1, let token = expression.first else {
            return nil
        }
        switch token.kind {
        case .string: return .string
        case .number: return Int(token.text) == nil ? .float : .int
        case .identifier where token.text == "true" || token.text == "false": return .bool
        default: return nil
        }
    }
}

extension AdaScriptViewProgram.Call {
    public var isCollection: Bool {
        symbol.text == "ForEach" || (symbol.text == "List" && !arguments.isEmpty)
    }
}

extension AdaScriptViewProgram {
    /// Resolve a condition once while linking the view or its detached preview action.
    package static func evaluatePredicate(_ expression: Expression, in environment: AdaScriptEnvironment) throws -> Bool {
        guard let hash = expression.first, hash.text == "#", expression.count > 1, hash.endOffset == expression[1].startOffset else {
            throw AdaScriptViewBuilderError(path: "<view>", line: (expression.first?.range.start.line ?? 0) + 1, message: "Expected #os or #available.")
        }
        var parser = AdaScriptConditionParser(path: "<view>", origin: hash.range, tokens: expression.dropFirst())
        let predicate = try parser.predicate()
        try parser.requireEnd()
        return predicate.evaluate(in: environment)
    }

    /// Use the same selected sources as the view. The preview evaluator rejects non-local effects.
    package static func previewAction(
        _ sources: [AdaScriptCompilerSource],
        script: String,
        method: String,
        environment: AdaScriptEnvironment
    ) throws -> (parameters: [String], instructions: [Instruction]) {
        var candidate: ([String], [Instruction])?
        for source in sources {
            let document = AdaScriptSyntaxParser(source: source.source, path: source.path).parse()
            let api = AdaScriptAvailabilityFile(document)
            if let error = api.issues.first { throw error }
            for type in document.types {
                guard let annotation = type.syntax.annotations.first(where: { $0.name == "scriptable" }),
                    let id = annotation.values.first(where: { $0.label == "id" }),
                    case let .string(value) = id.value, value == script else { continue }
                for function in type.functions where function.syntax.name == method {
                    guard candidate == nil, !function.syntax.isAsync, !function.syntax.isStatic,
                        function.syntax.annotations.contains(where: { $0.name == "uiAction" }),
                        let range = function.bodyRange, range.count <= 1024 else {
                        throw AdaScriptViewBuilderError(path: source.path, line: function.syntax.range.start.line + 1, message: "Invalid preview action \(script).\(method)")
                    }
                    if let contract = api.contracts.values.first(where: { $0.body == range }),
                       let missing = contract.requirements.first(where: { !$0.isSatisfied(in: environment) }) {
                        throw AdaScriptConditionDiagnostic(
                            path: source.path,
                            range: function.syntax.range,
                            message: "\(method) requires \(missing.subject.name) \(missing.minimum) or later."
                        )
                    }
                    var parser = ViewInstructionParser(path: source.path, tokens: document.tokens, cursor: range.lowerBound, end: range.upperBound)
                    let instructions = try parser.instructions(depth: 0)
                    guard parser.cursor == range.upperBound else { throw parser.error("Incomplete preview action") }
                    candidate = (function.syntax.parameters.map(\.name), instructions)
                }
            }
        }
        guard let candidate else {
            throw AdaScriptViewBuilderError(path: sources.first?.path ?? "", line: 1, message: "Missing preview action \(script).\(method). Use Play.")
        }
        return candidate
    }
}
