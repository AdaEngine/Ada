public enum AdaScriptSchemaParser {
    /// One ordered, validated projection for consumers that need the full runtime contract.
    public struct RuntimeMetadata: Equatable, Sendable {
        public internal(set) var schemas: [AdaScriptDataSchema] = []
        public internal(set) var networkCommands: [AdaScriptNetworkCommandSchema] = []
        public internal(set) var resourceBindings: [AdaScriptResourceBinding] = []
        public internal(set) var remoteCommandBindings: [AdaScriptRemoteCommandBinding] = []
        public internal(set) var rpcMethodBindings: [AdaScriptRPCMethodBinding] = []
        public internal(set) var systemCapabilities: [AdaScriptSystemCapabilities] = []
    }

    /// All projections must collect enum definitions from the same active lines they parse.
    private struct Projection {
        let sources: [AdaScriptCompilerSource]
        let enums: [String: [String]]

        init(_ inputs: [AdaScriptCompilerSource], context: AdaScriptBuildContext) throws {
            sources = try AdaScriptConditionalCompilation(sources: inputs, context: context).sources.sorted { $0.path < $1.path }
            enums = try collectEnums(sources)
        }

        func values<Value>(_ key: KeyPath<Parser.Output, [Value]>) throws -> [Value] {
            try sources.flatMap { source in
                var parser = Parser(source: source.source, path: source.path, enums: enums)
                return try parser.parse()[keyPath: key]
            }
        }
    }

    public static func runtimeMetadata(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> RuntimeMetadata {
        let projection = try Projection(sources, context: context)
        var metadata = RuntimeMetadata()
        for source in projection.sources {
            var parser = Parser(source: source.source, path: source.path, enums: projection.enums)
            let output = try parser.parse()
            metadata.schemas += output.schemas
            metadata.networkCommands += output.networkCommands
            metadata.resourceBindings += output.resourceBindings
            metadata.remoteCommandBindings += output.remoteCommandBindings
            metadata.rpcMethodBindings += output.rpcMethodBindings
            metadata.systemCapabilities += output.systemCapabilities
        }
        try validateSchemas(metadata.schemas)
        try validateCommands(metadata.networkCommands)
        return metadata
    }

    /// Collects every script `enum` (`enum Name { a, b = 2, c }`) so schema fields can name them.
    /// Only the case names matter to schemas; explicit raw values are accepted and ignored.
    static func collectEnums(_ sources: [AdaScriptCompilerSource]) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        for source in sources.sorted(by: { $0.path < $1.path }) {
            for declaration in AdaScriptSyntax.parse(source: source.source, path: source.path).enums {
                var seen = Set<String>()
                for name in declaration.cases {
                    guard seen.insert(name).inserted else {
                        throw AdaScriptSchemaError.invalidEnum(name: declaration.name, message: "duplicate case '\(name)'")
                    }
                }
                guard !declaration.cases.isEmpty else {
                    throw AdaScriptSchemaError.invalidEnum(name: declaration.name, message: "an enum used by data needs at least one case")
                }
                guard result.updateValue(declaration.cases, forKey: declaration.name) == nil else {
                    throw AdaScriptSchemaError.invalidEnum(name: declaration.name, message: "declared more than once")
                }
            }
        }
        return result
    }

    public static func parse(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptDataSchema] {
        let projection = try Projection(sources, context: context)
        let schemas = try projection.values(\.schemas)

        try validateSchemas(schemas)
        return schemas
    }

    private static func validateSchemas(_ schemas: [AdaScriptDataSchema]) throws {
        var ids = Set<String>()
        var names = Set<String>()
        for schema in schemas {
            guard ids.insert(schema.id).inserted else {
                throw AdaScriptSchemaError.duplicateID(schema.id)
            }
            guard names.insert(schema.name).inserted else {
                throw AdaScriptSchemaError.duplicateName(schema.name)
            }
        }
        // An alias is a key a scene may use, so it must not shadow another schema's name, id, or alias.
        var claimed = ids.union(names)
        for schema in schemas {
            for alias in schema.aliases {
                guard claimed.insert(alias).inserted else {
                    throw AdaScriptSchemaError.duplicateName(alias)
                }
            }
        }
    }

    public static func parseResourceBindings(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptResourceBinding] {
        let projection = try Projection(sources, context: context)
        let bindings = try projection.values(\.resourceBindings)
        return bindings
    }

    public static func parseNetworkCommands(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptNetworkCommandSchema] {
        let projection = try Projection(sources, context: context)
        let schemas = try projection.values(\.networkCommands)
        try validateCommands(schemas)
        return schemas
    }

    private static func validateCommands(_ schemas: [AdaScriptNetworkCommandSchema]) throws {
        var ids = Set<String>()
        var names = Set<String>()
        for schema in schemas {
            guard ids.insert(schema.id).inserted else {
                throw AdaScriptSchemaError.duplicateID(schema.id)
            }
            guard names.insert(schema.name).inserted else {
                throw AdaScriptSchemaError.duplicateName(schema.name)
            }
        }
    }

    public static func parseRemoteCommandBindings(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptRemoteCommandBinding] {
        let projection = try Projection(sources, context: context)
        let bindings = try projection.values(\.remoteCommandBindings)
        return bindings
    }

    public static func parseRPCMethodBindings(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptRPCMethodBinding] {
        let projection = try Projection(sources, context: context)
        let bindings = try projection.values(\.rpcMethodBindings)
        return bindings
    }

    public static func parseScriptables(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptableSchema] {
        let projection = try Projection(sources, context: context)
        let schemas = try projection.values(\.scriptables)

        var ids = Set<String>()
        var names = Set<String>()
        for schema in schemas {
            guard ids.insert(schema.id).inserted else {
                throw AdaScriptSchemaError.duplicateID(schema.id)
            }
            guard names.insert(schema.name).inserted else {
                throw AdaScriptSchemaError.duplicateName(schema.name)
            }
        }
        return schemas
    }

    public static func parseSystemCapabilities(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptSystemCapabilities] {
        let projection = try Projection(sources, context: context)
        let capabilities = try projection.values(\.systemCapabilities)
        return capabilities
    }

    public static func parseTools(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptToolSchema] {
        let projection = try Projection(sources, context: context)
        let schemas = try projection.values(\.tools)

        var ids = Set<String>()
        for schema in schemas {
            guard ids.insert(schema.id).inserted else {
                throw AdaScriptSchemaError.duplicateToolID(schema.id)
            }
        }
        return schemas
    }

    public static func parseViews(sources: [AdaScriptCompilerSource], context: AdaScriptBuildContext = .init()) throws -> [AdaScriptViewSchema] {
        let projection = try Projection(sources, context: context)
        var schemas = try projection.values(\.views)
        schemas += try AdaScriptViewProgram.parse(projection.sources).map(\.schema)

        var ids = Set<String>()
        var names = Set<String>()
        for schema in schemas {
            guard ids.insert(schema.id).inserted else {
                throw AdaScriptSchemaError.duplicateID(schema.id)
            }
            guard names.insert(schema.className).inserted else {
                throw AdaScriptSchemaError.duplicateName(schema.className)
            }
        }
        return schemas
    }
}

struct Annotation {
    let arguments: [String: Literal]
    let name: String
    let positionalArguments: [Literal]
}

enum Literal {
    case bool(Bool)
    case identifier(String)
    case list([Self])
    case number(String)
    case string(String)

    init(_ value: AdaScriptAnnotationValue) {
        switch value {
        case let .bool(value): self = .bool(value)
        case let .identifier(value): self = .identifier(value)
        case let .list(values): self = .list(values.map(Self.init))
        case let .number(value): self = .number(value)
        case let .string(value): self = .string(value)
        }
    }
}

struct Token {
    enum Kind {
        case identifier
        case number
        case punctuation
        case string
    }

    let endOffset: Int
    let kind: Kind
    let line: Int
    let startOffset: Int
    let text: String
}

struct Parser {
    struct Output {
        var networkCommands: [AdaScriptNetworkCommandSchema] = []
        var remoteCommandBindings: [AdaScriptRemoteCommandBinding] = []
        var rpcMethodBindings: [AdaScriptRPCMethodBinding] = []
        var resourceBindings: [AdaScriptResourceBinding] = []
        var schemas: [AdaScriptDataSchema] = []
        var scriptables: [AdaScriptableSchema] = []
        var systemCapabilities: [AdaScriptSystemCapabilities] = []
        var tools: [AdaScriptToolSchema] = []
        var views: [AdaScriptViewSchema] = []
    }

    let path: String
    let tokens: [Token]
    /// Script enums visible to field declarations, collected across the whole source set.
    let enums: [String: [String]]
    /// Annotations from the shared syntax tree, keyed by the offset of their `@`.
    let annotationsByOffset: [Int: AdaScriptAnnotationSyntax]
    /// Constants after `=`, from the shared syntax tree, keyed by the offset of that `=`.
    let defaultsByEquals: [Int: AdaScriptDefaultValueSyntax]
    /// Every `context.world` use from the shared syntax tree.
    let worldUses: [AdaScriptWorldUse]
    var index = 0
    var explicitResourceAccess: [String: AdaScriptResourceBinding.Access] = [:]

    init(source: String, path: String, enums: [String: [String]] = [:]) {
        var lexer = Lexer(source: AdaScriptContractReport.erase(source))
        self.tokens = lexer.lex()
        self.enums = enums
        self.path = path
        let syntax = AdaScriptSyntaxParser(source: source, path: path).parse().syntax
        self.annotationsByOffset = Dictionary(syntax.annotations.map { ($0.offsets.lowerBound, $0) }, uniquingKeysWith: { first, _ in first })
        self.worldUses = syntax.worldUses
        self.defaultsByEquals = Dictionary(syntax.defaultValues.map { ($0.equalsOffset, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
