public struct AdaScriptReferenceIndex: Sendable {
    public struct Location: Equatable, Hashable, Sendable {
        public let path: String
        public let range: AdaScriptSourceRange
    }

    public struct Declaration: Equatable, Sendable {
        public let location: Location
        public let name: String
        public let references: [Location]
    }

    private let files: [String: [Declaration]]

    /// Indexes statically resolved occurrences in target-relative project sources.
    public init(
        sources: [AdaScriptCompilerSource],
        context: AdaScriptBuildContext = .init(),
        resolveImport: ((String, String) -> String?)? = nil
    ) {
        let selection = try? AdaScriptConditionalCompilation(sources: sources, context: context)
        let documents = (selection?.sources ?? []).map {
            AdaScriptSyntaxParser(source: $0.source, path: $0.path).parse().includingInterpolations()
        }
        self.init(documents: documents, resolveImport: resolveImport)
    }

    init(documents: [AdaScriptParsedDocument], resolveImport: ((String, String) -> String?)? = nil) {
        var builder = ReferenceIndexBuilder()
        files = builder.build(documents: documents, resolveImport: resolveImport)
    }

    /// Returns nil for a file whose source cannot be analyzed.
    public func declarations(in path: String) -> [Declaration]? {
        files[path]
    }

    /// Ask the same scope walker that resolves methods, function parameters and import aliases.
    static func usesUnboundGlobal(_ name: String, in selection: AdaScriptConditionalCompilation) -> Bool {
        var builder = ReferenceIndexBuilder(watching: name)
        let documents = selection.sources.map {
            AdaScriptSyntaxParser(source: $0.source, path: $0.path).parse()
        }
        _ = builder.build(documents: documents, resolveImport: nil)
        return builder.usedGlobal
    }
}

private struct ReferenceIndexBuilder {
    typealias Location = AdaScriptReferenceIndex.Location
    typealias Declaration = AdaScriptReferenceIndex.Declaration
    typealias Scope = [String: Symbol]

    enum Kind: Equatable {
        case value
        case type
        case namespace(String)
        case ambiguous
    }

    struct Symbol {
        var kind = Kind.value
        var location: Location?
        var typeName: String?
        var initializerType: Location?
        var initializerTypeName: String?
        var isClassAlias = false
        var straightLineBody: Int?
    }

    private struct File {
        var document: AdaScriptParsedDocument
        var parser: AdaScriptSyntaxParser
        var own: Scope
        var exported: Scope
        var delimiters: [Int: Int]
    }

    private var files: [String: File] = [:]
    private var visible: [String: Scope] = [:]
    private var members: [Location: Scope] = [:]
    private var staticMembers: [Location: Scope] = [:]
    private var staticDeclarations = Set<Location>()
    private var superclasses: [Location: String] = [:]
    private var names: [Location: String] = [:]
    private var references: [Location: [Location]] = [:]
    private enum ConflictingWrite {
        case direct(Int)
        case indirect
    }

    private var conflictingWrites: [Location: ConflictingWrite] = [:]
    private var straightLineBody: Int?
    private var resolvesReferences = false
    private let watchedGlobal: String?
    private(set) var usedGlobal = false

    init(watching global: String? = nil) {
        watchedGlobal = global
    }

    mutating func build(documents: [AdaScriptParsedDocument], resolveImport: ((String, String) -> String?)?) -> [String: [Declaration]] {
        for document in documents {
            let parser = AdaScriptSyntaxParser(tokens: document.tokens, path: document.syntax.path)
            guard let delimiters = Self.matchDelimiters(document.tokens) else { continue }
            collect(document, parser: parser, delimiters: delimiters)
        }
        let paths = files.keys.sorted()
        for path in paths {
            guard let file = files[path] else { continue }
            visible[path] = file.own.merging(importedSymbols(in: file.document, resolveImport: resolveImport)) { _, _ in
                Symbol(kind: .ambiguous)
            }
        }
        for pass in 0...1 {
            resolvesReferences = pass == 1
            for path in paths {
                guard let file = files[path], let scope = visible[path] else { continue }
                walk(file, in: file.document.tokens.indices, scope: scope, owner: nil, collectedDeclarations: true)
            }
        }
        var result = Dictionary(uniqueKeysWithValues: paths.map { ($0, [Declaration]()) })
        for (location, name) in names {
            result[location.path, default: []].append(
                Declaration(location: location, name: name, references: references[location] ?? [])
            )
        }
        return result.mapValues {
            $0.sorted { Self.precedes($0.location.range.start, $1.location.range.start) }
        }
    }

    private mutating func collect(_ document: AdaScriptParsedDocument, parser: AdaScriptSyntaxParser, delimiters: [Int: Int]) {
        let path = document.syntax.path
        let tokens = document.tokens
        let positions = Dictionary(uniqueKeysWithValues: tokens.indices.map { (tokens[$0].range.start, $0) })
        var own: Scope = [:]
        var exported: Scope = [:]
        func add(_ name: String, _ symbol: Symbol, visibility: AdaScriptDeclarationVisibility) {
            Self.insert(symbol, name: name, into: &own)
            if visibility == .public { Self.insert(symbol, name: name, into: &exported) }
        }
        for binding in document.bindings {
            let symbol = register(binding, path: path, tokens: tokens, positions: positions)
            add(binding.syntax.name, symbol, visibility: binding.syntax.visibility)
        }
        for function in document.functions {
            let symbol = register(function, path: path, tokens: tokens, positions: positions)
            add(function.syntax.name, symbol, visibility: function.syntax.visibility)
        }
        for type in document.types {
            guard let index = positions[type.syntax.range.start], tokens.indices.contains(index + 1) else { continue }
            let location = Location(path: path, range: tokens[index + 1].range)
            add(type.syntax.name, Symbol(kind: .type, location: location), visibility: type.syntax.visibility)
            if type.syntax.kind == .class, tokens.indices.contains(index + 4),
                tokens[index + 2].text == ":", tokens[index + 3].kind == .identifier, tokens[index + 4].text == "{" {
                superclasses[location] = tokens[index + 3].text
            }
            var scope: Scope = [:]
            var staticScope: Scope = [:]
            for binding in type.bindings {
                let symbol = register(binding, path: path, tokens: tokens, positions: positions)
                if binding.syntax.isStatic {
                    if let location = symbol.location { staticDeclarations.insert(location) }
                    Self.insert(symbol, name: binding.syntax.name, into: &staticScope)
                } else {
                    Self.insert(symbol, name: binding.syntax.name, into: &scope)
                }
            }
            for function in type.functions {
                let symbol = register(function, path: path, tokens: tokens, positions: positions)
                if function.syntax.isStatic {
                    if let location = symbol.location { staticDeclarations.insert(location) }
                    Self.insert(symbol, name: function.syntax.name, into: &staticScope)
                } else {
                    Self.insert(symbol, name: function.syntax.name, into: &scope)
                }
            }
            members[location] = scope
            staticMembers[location] = staticScope
        }
        files[path] = File(document: document, parser: parser, own: own, exported: exported, delimiters: delimiters)
    }

    private mutating func register(
        _ syntax: AdaScriptParsedBinding, path: String, tokens: [AdaScriptAnalysisToken], positions: [AdaScriptSourcePosition: Int]
    ) -> Symbol {
        guard let index = positions[syntax.syntax.range.start], tokens.indices.contains(index + 1) else {
            return Symbol(kind: .ambiguous)
        }
        let location = Location(path: path, range: tokens[index + 1].range)
        names[location] = syntax.syntax.name
        let classAlias = syntax.initializerRange.map { $0.count == 1 && tokens[$0.lowerBound].kind == .identifier } == true
        let inferredTypeName = syntax.initializerRange.flatMap { range -> String? in
            if classAlias { return tokens[range.lowerBound].text }
            let opening = range.lowerBound + 1
            guard range.contains(opening), tokens[opening].text == "(",
                Self.matchingParenthesis(at: opening, in: range, tokens: tokens) == range.upperBound - 1 else { return nil }
            return tokens[range.lowerBound].text
        }
        return Symbol(
            location: location, typeName: syntax.syntax.declaredType?.displayName, initializerTypeName: inferredTypeName,
            isClassAlias: classAlias && syntax.syntax.declaredType == nil
        )
    }

    private static func matchingParenthesis(at opening: Int, in range: Range<Int>, tokens: [AdaScriptAnalysisToken]) -> Int? {
        var depth = 1
        for index in (opening + 1)..<range.upperBound {
            switch tokens[index].text {
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth == 0 { return index }
            default: break
            }
        }
        return nil
    }

    private mutating func register(
        _ syntax: AdaScriptParsedFunction, path: String, tokens: [AdaScriptAnalysisToken], positions: [AdaScriptSourcePosition: Int]
    ) -> Symbol {
        guard let index = positions[syntax.syntax.range.start], tokens.indices.contains(index + 1) else {
            return Symbol(kind: .ambiguous)
        }
        let location = Location(path: path, range: tokens[index + 1].range)
        names[location] = syntax.syntax.name
        return Symbol(location: location, typeName: syntax.syntax.returnType?.displayName)
    }

    private func importedSymbols(in document: AdaScriptParsedDocument, resolveImport: ((String, String) -> String?)?) -> Scope {
        var scope: Scope = [:]
        for item in document.syntax.imports {
            let path: String?
            if let resolveImport {
                path = resolveImport(item.path, document.syntax.path)
            } else if case let .source(target) = try? AdaScriptModulePaths.resolveImport(item.path, from: document.syntax.path) {
                path = target
            } else {
                path = nil
            }
            guard let target = path, let symbols = files[target]?.exported else { continue }
            switch item.kind {
            case let .selected(bindings):
                for binding in bindings {
                    Self.insert(symbols[binding.name] ?? Symbol(kind: .ambiguous), name: binding.localName, into: &scope)
                }
            case let .namespace(alias):
                Self.insert(Symbol(kind: .namespace(target)), name: alias, into: &scope)
            }
        }
        return scope
    }

    private mutating func walk(
        _ file: File,
        in range: Range<Int>,
        scope initialScope: Scope,
        owner: Location?,
        collectedDeclarations: Bool,
        directBody: Int? = nil
    ) {
        let parentBody = straightLineBody
        straightLineBody = directBody
        defer { straightLineBody = parentBody }
        let tokens = file.document.tokens
        let path = file.document.syntax.path
        var scope = initialScope
        var cursor = range.lowerBound
        while cursor < range.upperBound {
            let token = tokens[cursor]
            let next = cursor + 1
            if token.text == "import", let item = file.document.syntax.imports.first(where: { $0.offsets.lowerBound == token.startOffset }) {
                cursor = tokens[next..<range.upperBound].firstIndex { $0.startOffset >= item.offsets.upperBound } ?? range.upperBound
            } else if token.text == "#", cursor + 2 < range.upperBound, ["os", "available"].contains(tokens[next].text),
                      tokens[cursor + 2].text == "(", let end = file.delimiters[cursor + 2] {
                cursor = end + 1
            } else if token.text == "@" {
                let afterName = min(cursor + 2, range.upperBound)
                cursor = file.delimiters[afterName].map { tokens[afterName].text == "(" ? $0 + 1 : afterName } ?? afterName
            } else if ["class", "struct", "enum"].contains(token.text), collectedDeclarations, next < range.upperBound,
                let brace = tokens[next..<range.upperBound].firstIndex(where: { $0.text == "{" }),
                let end = file.delimiters[brace], end < range.upperBound {
                let type = Location(path: path, range: tokens[next].range)
                let typeScope = scope.merging(memberScope(for: type, isStatic: false)) { _, member in member }
                walk(file, in: (brace + 1)..<end, scope: typeScope, owner: type, collectedDeclarations: true)
                cursor = end + 1
            } else if token.text == "func", let nextIndex = walkFunction(
                file, at: cursor, upperBound: range.upperBound, scope: &scope, owner: owner, local: !collectedDeclarations
            ) {
                cursor = nextIndex
            } else if token.text == "for", let nextIndex = walkLoop(file, at: cursor, upperBound: range.upperBound, scope: scope, owner: owner) {
                cursor = nextIndex
            } else if (token.text == "var" || token.text == "const"), next < range.upperBound,
                let parsed = file.parser.parseBinding(at: cursor, annotations: [], visibility: .private, upperBound: range.upperBound) {
                let location = Location(path: path, range: tokens[next].range)
                let initializerScope: Scope
                if collectedDeclarations, let owner, staticDeclarations.contains(location) {
                    initializerScope = (visible[path] ?? [:]).merging(memberScope(for: owner, isStatic: true)) { _, member in member }
                } else {
                    initializerScope = scope
                }
                let inferred = parsed.value.initializerRange.flatMap { initializer -> (Location, Bool)? in
                    walk(file, in: initializer, scope: initializerScope, owner: owner, collectedDeclarations: false, directBody: directBody)
                    guard !initializer.isEmpty else { return nil }
                    guard let resolved = expression(file, endingAt: initializer.upperBound - 1, scope: initializerScope),
                          resolved.start == initializer.lowerBound,
                          let type = resultType(of: resolved.symbol, in: path) else { return nil }
                    return (type, resolved.isClass)
                }
                if !collectedDeclarations {
                    names[location] = tokens[next].text
                    scope[tokens[next].text] = Symbol(
                        location: location,
                        typeName: parsed.value.syntax.declaredType?.displayName,
                        initializerType: inferred?.0,
                        isClassAlias: inferred?.1 ?? false,
                        straightLineBody: directBody
                    )
                }
                cursor = parsed.nextIndex
            } else if token.text == "{", let end = file.delimiters[cursor], end < range.upperBound {
                walk(file, in: next..<end, scope: scope, owner: owner, collectedDeclarations: false)
                cursor = end + 1
            } else {
                if token.kind == .identifier {
                    recordUse(file, at: cursor, scope: scope)
                }
                cursor = next
            }
        }
    }

    private mutating func walkFunction(
        _ file: File, at index: Int, upperBound: Int, scope: inout Scope, owner: Location?, local: Bool
    ) -> Int? {
        let tokens = file.document.tokens
        guard index + 1 < upperBound else { return nil }
        if let function = file.parser.parseFunction(at: index, annotations: [], isAsync: false, visibility: .private, upperBound: upperBound) {
            if local {
                let name = function.value.syntax.name
                let location = Location(path: file.document.syntax.path, range: tokens[index + 1].range)
                names[location] = name
                scope[name] = Symbol(location: location, typeName: function.value.syntax.returnType?.displayName)
            }
            if let body = function.value.bodyRange {
                var functionScope = scope
                if !local, let owner, staticDeclarations.contains(Location(path: owner.path, range: tokens[index + 1].range)) {
                    functionScope = (visible[owner.path] ?? [:]).merging(memberScope(for: owner, isStatic: true)) { _, member in member }
                }
                for parameter in function.value.syntax.parameters {
                    functionScope[parameter.name] = parameterSymbol(parameter, in: file, body: body.lowerBound)
                }
                walk(file, in: body, scope: functionScope, owner: owner, collectedDeclarations: false, directBody: body.lowerBound)
            }
            return function.nextIndex
        }
        let start = index + 1
        guard tokens[start].text == "(", let end = file.delimiters[start],
              end + 1 < upperBound, tokens[end + 1].text == "{", let last = file.delimiters[end + 1] else { return nil }
        var functionScope = scope
        for parameter in file.parser.parseParameters(in: (start + 1)..<end) {
            functionScope[parameter.name] = parameterSymbol(parameter, in: file, body: end + 2)
        }
        walk(file, in: (end + 2)..<last, scope: functionScope, owner: owner, collectedDeclarations: false, directBody: end + 2)
        return last + 1
    }

    private func parameterSymbol(_ parameter: AdaScriptParameterSyntax, in file: File, body: Int) -> Symbol {
        Symbol(
            location: Location(path: file.document.syntax.path, range: parameter.range),
            typeName: parameter.declaredType?.displayName,
            straightLineBody: body
        )
    }

    private mutating func walkLoop(
        _ file: File, at index: Int, upperBound: Int, scope: Scope, owner: Location?
    ) -> Int? {
        let tokens = file.document.tokens
        let open = index + 1
        guard open + 3 < upperBound, tokens[open].text == "(", let close = file.delimiters[open],
            close + 1 < upperBound, tokens[close + 1].text == "{", let last = file.delimiters[close + 1] else { return nil }
        let binding = tokens[open + 1].text == "var" ? open + 2 : open + 1
        guard binding + 1 < close, tokens[binding].kind == .identifier, tokens[binding + 1].text == "in" else { return nil }
        let path = file.document.syntax.path
        let location = Location(path: path, range: tokens[binding].range)
        walk(file, in: (binding + 2)..<close, scope: scope, owner: owner, collectedDeclarations: false)
        names[location] = tokens[binding].text
        var bodyScope = scope
        bodyScope[tokens[binding].text] = Symbol(location: location)
        walk(file, in: (close + 2)..<last, scope: bodyScope, owner: owner, collectedDeclarations: false)
        return last + 1
    }

    private mutating func recordUse(_ file: File, at index: Int, scope: Scope) {
        let tokens = file.document.tokens
        let path = file.document.syntax.path
        if index > 0, index + 1 < tokens.count, tokens[index + 1].text == ":",
            ["(", ",", "["].contains(tokens[index - 1].text) { return }
        if let watchedGlobal, resolvesReferences, tokens[index].text == watchedGlobal, scope[watchedGlobal] == nil,
           index == 0 || tokens[index - 1].text != "." {
            usedGlobal = true
        }
        guard let symbol = resolvedSymbol(file, at: index, scope: scope),
            symbol.kind == .value, let declaration = symbol.location else { return }
        if resolvesReferences {
            if names[declaration] != nil {
                references[declaration, default: []].append(Location(path: path, range: tokens[index].range))
            }
        } else if Self.isAssignment(after: index, tokens: tokens),
                  !preservesDeclaredType(symbol, after: index, in: file, scope: scope) {
            let startsStatement = index == straightLineBody || (index > 0 && [";", "}"].contains(tokens[index - 1].text))
            if let body = straightLineBody, body == symbol.straightLineBody, startsStatement {
                if conflictingWrites[declaration] == nil {
                    conflictingWrites[declaration] = .direct(index)
                }
            } else {
                conflictingWrites[declaration] = .indirect
            }
        }
    }

    /// A typed local can be assigned another instance of its declared class. A
    /// conflicting write in dynamic code makes the eventual receiver ambiguous.
    private func preservesDeclaredType(_ symbol: Symbol, after index: Int, in file: File, scope: Scope) -> Bool {
        let tokens = file.document.tokens
        let path = file.document.syntax.path
        guard symbol.typeName != nil, tokens[index + 1].text == "=", let declared = resultType(of: symbol, in: path) else {
            return false
        }
        let start = index + 2
        var end = start
        while end < tokens.count && ![";", ",", "}", ")", "]", "="].contains(tokens[end].text) {
            end = (file.delimiters[end] ?? end) + 1
        }
        guard start < end, let rhs = expression(file, endingAt: end - 1, scope: scope), rhs.start == start, !rhs.isClass else {
            return false
        }
        return resultType(of: rhs.symbol, in: path) == declared
    }

    private struct Expression {
        let symbol: Symbol
        var start: Int
        var isCall = false

        var isClass: Bool { !isCall && (symbol.kind == .type || symbol.isClassAlias) }
    }

    private func resolvedSymbol(_ file: File, at index: Int, scope: Scope) -> Symbol? {
        expression(file, endingAt: index, scope: scope)?.symbol
    }

    /// Keep a whole postfix chain. A grouped expression must consume everything inside
    /// its parentheses, otherwise a ternary could borrow the type of its last operand.
    private func expression(_ file: File, endingAt index: Int, scope: Scope, depth: Int = 0) -> Expression? {
        let tokens = file.document.tokens
        guard depth < 64, tokens.indices.contains(index) else {
            return nil
        }
        if tokens[index].text == ")", let open = file.delimiters[index] {
            if open > 0, Self.followsCallee(tokens[open - 1]) {
                guard var call = expression(file, endingAt: open - 1, scope: scope, depth: depth + 1), !call.isCall else {
                    return nil
                }
                call.isCall = true
                return call
            }
            guard open + 1 < index, var group = expression(file, endingAt: index - 1, scope: scope, depth: depth + 1),
                  group.start == open + 1 else { return nil }
            group.start = open
            return group
        }
        guard tokens[index].kind == .identifier else {
            return nil
        }
        let name = tokens[index].text
        guard index > 0, tokens[index - 1].text == "." else {
            return scope[name].map { Expression(symbol: typeAtUse($0, index: index, in: file), start: index) }
        }
        guard let receiver = expression(file, endingAt: index - 2, scope: scope, depth: depth + 1),
              let symbol = member(name, of: receiver, in: file.document.syntax.path) else { return nil }
        return Expression(symbol: typeAtUse(symbol, index: index, in: file), start: receiver.start)
    }

    /// Only uses on the same straight-line path are known to precede a write.
    /// Captures and repeated scopes may execute after a textually later write.
    private func typeAtUse(_ symbol: Symbol, index: Int, in file: File) -> Symbol {
        guard let location = symbol.location, let write = conflictingWrites[location] else {
            return symbol
        }
        if case let .direct(writeIndex) = write, index < writeIndex, location.path == file.document.syntax.path,
           let straightLineBody, symbol.straightLineBody == straightLineBody {
            return symbol
        }
        return Symbol(kind: symbol.kind, location: location)
    }

    private static func followsCallee(_ token: AdaScriptAnalysisToken) -> Bool {
        if token.text == ")" || token.text == "]" {
            return true
        }
        return token.kind == .identifier && !["return", "if", "while", "and", "or", "not"].contains(token.text)
    }

    private func member(_ name: String, of receiver: Expression, in path: String) -> Symbol? {
        if case let .namespace(target) = receiver.symbol.kind {
            return files[target]?.exported[name]
        }
        guard let type = resultType(of: receiver.symbol, in: path) else {
            return nil
        }
        if receiver.isClass {
            return staticMembers[type]?[name]
        }
        var ancestor: Location? = type
        var visited = Set<Location>()
        while let current = ancestor, visited.insert(current).inserted {
            if let member = members[current]?[name] {
                return member
            }
            ancestor = superclass(of: current)
        }
        return nil
    }

    private func memberScope(for type: Location, isStatic: Bool) -> Scope {
        if isStatic {
            var result = staticMembers[type] ?? [:]
            result["self"] = Symbol(kind: .type, location: type)
            return result
        }
        var result: Scope = [:]
        var ancestor: Location? = type
        var visited = Set<Location>()
        while let current = ancestor, visited.insert(current).inserted {
            result.merge(members[current] ?? [:]) { derived, _ in derived }
            ancestor = superclass(of: current)
        }
        result["self"] = Symbol(initializerType: type)
        if let parent = superclass(of: type) {
            result["super"] = Symbol(initializerType: parent)
        }
        return result
    }

    private func superclass(of type: Location) -> Location? {
        guard let name = superclasses[type], let parent = visible[type.path]?[name], parent.kind == .type else { return nil }
        return parent.location
    }

    private func resultType(of symbol: Symbol, in path: String) -> Location? {
        if symbol.kind == .type { return symbol.location }
        if let name = symbol.typeName, let type = visible[symbol.location?.path ?? path]?[name], type.kind == .type {
            return type.location
        }
        if let name = symbol.initializerTypeName, let type = visible[symbol.location?.path ?? path]?[name], type.kind == .type {
            return type.location
        }
        return symbol.initializerType
    }

    private static func isAssignment(after index: Int, tokens: [AdaScriptAnalysisToken]) -> Bool {
        guard tokens.indices.contains(index + 1) else { return false }
        let next = tokens[index + 1].text
        let following = tokens.indices.contains(index + 2) ? tokens[index + 2].text : nil
        if next == "=" { return following != "=" }
        return following == "=" && ["+", "-", "*", "/", "%", "&", "|", "^"].contains(next)
    }

    private static func insert(_ symbol: Symbol, name: String, into scope: inout Scope) {
        scope[name] = scope[name] == nil ? symbol : Symbol(kind: .ambiguous)
    }

    private static func matchDelimiters(_ tokens: [AdaScriptAnalysisToken]) -> [Int: Int]? {
        let pairs = [")": "(", "]": "[", "}": "{"]
        var stack: [Int] = []
        var delimiters: [Int: Int] = [:]
        for index in tokens.indices where tokens[index].kind == .punctuation {
            let token = tokens[index].text
            if token == "(" || token == "[" || token == "{" {
                stack.append(index)
            } else if let expected = pairs[token] {
                guard let start = stack.popLast(), tokens[start].text == expected else { return nil }
                delimiters[start] = index
                delimiters[index] = start
            }
        }
        return stack.isEmpty ? delimiters : nil
    }

    private static func precedes(_ lhs: AdaScriptSourcePosition, _ rhs: AdaScriptSourcePosition) -> Bool {
        (lhs.line, lhs.utf16Column) < (rhs.line, rhs.utf16Column)
    }
}
