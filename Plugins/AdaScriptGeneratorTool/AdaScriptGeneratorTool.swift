import AdaScriptCompilerCore
import Foundation

private enum GeneratorError: Error, CustomStringConvertible {
    case invalidArguments
    case missingDestination

    var description: String {
        switch self {
        case .missingDestination:
            "Target-dependent AdaScript requires --platform or a project with an active destination."
        case .invalidArguments:
            "Usage: AdaScriptGeneratorTool --output <path> --root <target-directory> --module-name <name>"
                + " [--libraries-root <path>] [--strict] [--configuration debug|release] [--platform <os>]"
                + " [--minimum-version <version>] [script.ada ...]"
        }
    }
}

@main
struct AdaScriptGeneratorTool {
    static func main() {
        do {
            try generate()
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
            exit(1)
        }
    }

    private static func generate() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count >= 6,
              arguments[0] == "--output",
              arguments[2] == "--root",
              arguments[4] == "--module-name" else {
            throw GeneratorError.invalidArguments
        }

        let outputURL = URL(fileURLWithPath: arguments[1], isDirectory: false)
        let rootURL = URL(fileURLWithPath: arguments[3], isDirectory: true)
        let moduleName = arguments[5]
        var remaining = Array(arguments.dropFirst(6))
        var librariesRoot: URL?
        var typeChecking: AdaScriptTypeCheckingMode?
        var configuration: AdaScriptBuildContext.Configuration?
        var platform: AdaScriptPlatform?
        var minimum: AdaScriptVersion?
        while let option = remaining.first, option.hasPrefix("--") {
            remaining.removeFirst()
            if option == "--strict" {
                typeChecking = .strict
                continue
            }
            guard !remaining.isEmpty else { throw GeneratorError.invalidArguments }
            let argument = remaining.removeFirst()
            switch option {
            case "--libraries-root": librariesRoot = URL(fileURLWithPath: argument, isDirectory: true)
            case "--configuration":
                guard let value = AdaScriptBuildContext.Configuration(rawValue: argument) else { throw GeneratorError.invalidArguments }
                configuration = value
            case "--platform":
                guard let value = AdaScriptPlatform(rawValue: argument) else { throw GeneratorError.invalidArguments }
                platform = value
            case "--minimum-version":
                guard let value = AdaScriptVersion(argument) else { throw GeneratorError.invalidArguments }
                minimum = value
            default: throw GeneratorError.invalidArguments
            }
        }
        let project = try librariesRoot.flatMap(AdaScriptProjectSettings.load(at:))
        // A deployment floor belongs to its destination. Never carry the project's
        // floor into an explicit cross-platform invocation.
        let destination = platform ?? project?.platform ?? .current
        let inheritedMinimum = project?.platform == destination ? AdaScriptEnvironment.studioDestination(destination).osVersion : nil
        let context = AdaScriptBuildContext(
            configuration: configuration ?? project?.build.configuration ?? .current,
            defines: project?.build.adaScriptDefines ?? [],
            target: .init(platform: destination, osVersion: minimum ?? inheritedMinimum)
        )
        let scriptURLs = remaining.map { URL(fileURLWithPath: $0, isDirectory: false) }
        let generatedSource = try makeGeneratedSource(
            moduleName: moduleName,
            scriptURLs: scriptURLs,
            rootURL: rootURL,
            librariesRoot: librariesRoot,
            typeChecking: typeChecking ?? project?.build.adaScriptTypeChecking ?? .dynamic,
            project: project,
            hasDestination: platform != nil || project != nil,
            context: context
        )

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if (try? String(contentsOf: outputURL, encoding: .utf8)) != generatedSource {
            try generatedSource.write(to: outputURL, atomically: true, encoding: .utf8)
        }
    }

    /// SwiftPM may expose the tools host's compilation conditions to a build plugin.
    /// The Swift consumer is compiled for the real destination and can check the match.
    private static func destinationCheck(_ platform: AdaScriptPlatform) -> String {
        let condition = platform == .web ? "os(WASI) || arch(wasm32)" : "os(\(platform.rawValue))"
        return """
        #if !(\(condition))
        #error("AdaScript selected \(platform.rawValue) for a different Swift destination. Set ADAENGINE_ADASCRIPT_PLATFORM to the target OS and rebuild.")
        #endif
        """
    }

    private static func makeGeneratedSource(
        moduleName: String,
        scriptURLs: [URL],
        rootURL: URL,
        librariesRoot: URL?,
        typeChecking: AdaScriptTypeCheckingMode,
        project: AdaScriptProjectSettings?,
        hasDestination: Bool,
        context: AdaScriptBuildContext
    ) throws -> String {
        var inputs = try scriptURLs.compactMap { scriptURL -> AdaScriptCompilerSource? in
            if let librariesRoot, let project {
                let relative = relativePath(for: scriptURL, rootURL: librariesRoot)
                guard project.build.includes(relative) else {
                    return nil
                }
            }
            let source = try String(contentsOf: scriptURL, encoding: .utf8)
            return .init(path: relativePath(for: scriptURL, rootURL: rootURL), source: source)
        }
        if let librariesRoot {
            inputs += try AdaScriptLibraryLock.load(at: librariesRoot).loadSources(at: librariesRoot)
        }
        let selection = try AdaScriptConditionalCompilation(sources: inputs, context: context)
        let requiresPlatform = selection.requiresTargetPlatform
        guard hasDestination || !requiresPlatform else { throw GeneratorError.missingDestination }
        try AdaScriptModuleGraph(selection: selection).validateImports()
        let compilerSources = try AdaScriptContractReport.prepare(
            selection.sources, mode: project?.build.adaScriptContracts ?? .auto, context: context
        )
        let contracts = try librariesRoot.map { try AdaScriptSwiftProtocol.contracts(at: $0) } ?? [.noise2D]
        let interfaces = AdaScriptSwiftProtocolAnalyzer.analyze(sources: compilerSources, contracts: contracts)
        guard interfaces.diagnostics.isEmpty else { throw AdaScriptSwiftProtocolValidationError(diagnostics: interfaces.diagnostics) }
        let schemas = try AdaScriptSchemaParser.parse(sources: compilerSources)
        var analysisEnvironment = AdaScriptTypeEnvironment.standard
        analysisEnvironment.register(schemas: schemas)
        let analysis = AdaScriptAnalyzer.analyze(sources: compilerSources, environment: analysisEnvironment, context: context)
        try analysis.requireValidTypes(mode: typeChecking)
        for issue in selection.warnings + analysis.conditionDiagnostics {
            FileHandle.standardError.write(Data((issue.description + "\n").utf8))
        }
        _ = try AdaScriptSchemaParser.parseNetworkCommands(sources: compilerSources)
        _ = try AdaScriptUIActionDeclarations.parse(sources: compilerSources)
        let scriptables = try AdaScriptSchemaParser.parseScriptables(sources: compilerSources)
        let views = try AdaScriptSchemaParser.parseViews(sources: compilerSources)
        let hasSystems = try !AdaScriptSchemaParser.parseSystemCapabilities(sources: compilerSources).isEmpty

        let scriptsDeclaration = embeddedSourcesDeclaration(compilerSources)
        let dataDeclarations = (enumDeclarations(schemas, moduleName: moduleName) + schemas.map { schemaDeclaration($0, moduleName: moduleName) })
            .joined(separator: "\n\n")
        let registrations = schemas
            .map { schemaRegistration($0, moduleName: moduleName) }
            .joined(separator: "\n        ")
        let scriptableRegistration = scriptableRegistration(scriptables)
        let viewAccessors = AdaScriptViewSourceGenerator.accessors(views, moduleName: moduleName)
        let viewRegistration = AdaScriptViewSourceGenerator.registration(views, moduleName: moduleName)
        let systemRegistration = systemRegistration(hasSystems: hasSystems || !interfaces.conformances.isEmpty, moduleName: moduleName)

        let multiplayerImport = schemas.contains(where: { $0.replication != nil }) ? "import AdaMultiplayer" : ""
        return """
        // This file is generated by AdaScriptBuildPlugin. Do not edit.
        \(requiresPlatform ? destinationCheck(context.target.platform) : "")
        import AdaEngine
        \(multiplayerImport)

        \(dataDeclarations)

        \(viewAccessors)

        struct AdaScriptPluginsGenerated: Plugin {
            @MainActor
            func setup(in app: borrowing AppWorlds) {
                \(registrations)
                guard !Self.sources.isEmpty else { return }
                do {
                    \(scriptableRegistration)
                    \(viewRegistration)
                    \(systemRegistration)
                } catch {
                    print("AdaEngine: failed to load Ada Script module \\(Self.moduleName): \\(error)")
                }
            }

            private static let moduleName = \(swiftStringLiteral(moduleName))
            private static let sources: [AdaScriptSource] = \(scriptsDeclaration)
        }

        """
    }

    private static func embeddedSourcesDeclaration(_ scripts: [AdaScriptCompilerSource]) -> String {
        let entries = scripts
            .map { script in
                "        AdaScriptSource(path: \(swiftStringLiteral(script.path)), source: \(swiftStringLiteral(script.source)))"
            }
            .joined(separator: ",\n")
        return entries.isEmpty ? "[]" : "[\n\(entries)\n    ]"
    }

    private static func scriptableRegistration(_ scriptables: [AdaScriptableSchema]) -> String {
        guard !scriptables.isEmpty else {
            return ""
        }
        let declarations = scriptables
            .map(scriptableSchemaDeclaration)
            .joined(separator: ",\n")
        return """
                try AdaScriptObjectRegistration.register(
                    schemas: [
        \(declarations)
                    ],
                    sources: Self.sources,
                    moduleName: Self.moduleName,
                    context: .init(target: .running())
                )
        """
    }

    private static func systemRegistration(hasSystems: Bool, moduleName: String) -> String {
        guard hasSystems else {
            return ""
        }
        return """
                app.addPlugin(
                    try AdaScriptPlugin(
                        sources: Self.sources,
                        name: \(swiftStringLiteral(moduleName)),
                        context: .init(target: .running())
                    )
                )
        """
    }

    private static func scriptableSchemaDeclaration(_ schema: AdaScriptableSchema) -> String {
        let aliases = schema.aliases.map(swiftStringLiteral).joined(separator: ", ")
        let bindings = schema.bindings
            .map(scriptableBindingDeclaration)
            .joined(separator: ", ")
        let fields = schema.fields
            .map { field in
                "\(swiftStringLiteral(field.name)): \(reflectedFieldValue(field.defaultValue))"
            }
            .joined(separator: ", ")
        return """
                        AdaScriptObjectSchema(
                            identifier: \(swiftStringLiteral(schema.id)),
                            className: \(swiftStringLiteral(schema.name)),
                            version: \(schema.version),
                            aliases: [\(aliases)],
                            bindings: [\(bindings)],
                            fields: [\(fields)]
                        )
        """
    }

    private static func scriptableBindingDeclaration(_ binding: AdaScriptableBinding) -> String {
        let kind: String
        switch binding.kind {
        case .component(let required):
            kind = ".component(required: \(required))"
        case .resource(let optional):
            kind = ".resource(optional: \(optional))"
        }
        return """
        AdaScriptObjectBinding(
            kind: \(kind),
            propertyName: \(swiftStringLiteral(binding.propertyName)),
            typeName: \(swiftStringLiteral(binding.typeName))
        )
        """
    }

    private static func reflectedFieldValue(_ value: AdaScriptSchemaField.Value) -> String {
        switch value {
        case .bool(let value): ".bool(\(value))"
        case .double(let value): ".double(\(value))"
        case .int(let value): ".int(\(value))"
        case .string(let value): ".string(\(swiftStringLiteral(value)))"
        // Scriptable fields are scalar-only; structured values never reach this switch from the schema parser.
        case .vector(let components): ".array([\(components.map { ".double(\($0))" }.joined(separator: ", "))])"
        case .color(let components): ".array([\(components.map { ".double(\($0))" }.joined(separator: ", "))])"
        case .enumeration(_, _, let selected): ".string(\(swiftStringLiteral(selected)))"
        case .entity: ".int(-1)"
        case .asset(let path): path.map { ".string(\(swiftStringLiteral($0)))" } ?? ".null"
        }
    }

    private static func schemaDeclaration(_ schema: AdaScriptDataSchema, moduleName: String) -> String {
        let typeName = generatedTypeName(schema, moduleName: moduleName)
        let fields = schema.fields
            .map { field in
                "    var \(field.name): \(swiftType(field.defaultValue, moduleName: moduleName)) = \(swiftDefault(field.defaultValue, moduleName: moduleName))"
            }
            .joined(separator: "\n")
        switch schema.kind {
        case .component:
            if let replication = schema.replication {
                let codingKeys = schema.fields.compactMap { field -> String? in
                    guard let network = field.network else {
                        return nil
                    }
                    return "        case \(field.name) = \(swiftStringLiteral(String(network.tag)))"
                }.joined(separator: "\n")
                return """
                @Component(required: [ReplicatedEntity.self])
                struct \(typeName): Codable, Sendable {
                \(fields)

                    private enum CodingKeys: String, CodingKey {
                \(codingKeys)
                    }
                }

                extension \(typeName): NetworkReplicatedComponent {
                    static var networkDescriptor: NetworkTypeDescriptor {
                        NetworkTypeDescriptor(
                            typeID: \(swiftStringLiteral(schema.id)),
                            version: \(replication.version),
                            kind: .component,
                            authority: \(networkAuthority(replication.authority)),
                            visibility: \(networkVisibility(replication.visibility)),
                            fields: [
                \(networkFieldDescriptors(schema))
                            ]
                        )
                    }
                }
                """
            }
            return """
            @Component
            struct \(typeName): Codable, Sendable {
            \(fields)
            }
            """
        case .resource:
            return """
            struct \(typeName): Codable, Resource, Sendable {
            \(fields)
            }
            """
        }
    }

    private static func schemaRegistration(_ schema: AdaScriptDataSchema, moduleName: String) -> String {
        let typeName = generatedTypeName(schema, moduleName: moduleName)
        let names = "[\(([schema.name, schema.id] + schema.aliases).map(swiftStringLiteral).joined(separator: ", "))]"
        switch schema.kind {
        case .component:
            let typeRegistration = "RuntimeTypeRegistry.registerComponent(\(typeName).self, names: \(names), makeDefault: { \(typeName)() })"
            if schema.replication != nil {
                return "app.registerReplicatedComponent(\(typeName).self)\n        \(typeRegistration)"
            }
            return typeRegistration
        case .resource(let autoInsert):
            let fieldDescriptors = resourceFieldDescriptors(schema, typeName: typeName, moduleName: moduleName)
            let registration = """
            RuntimeTypeRegistry.registerResource(\(typeName).self, names: \(names))
                    RuntimeResourceReflectionRegistry.register(\(typeName).self, fields: [
            \(fieldDescriptors)
                    ])
            """
            return autoInsert ? "\(registration)\n        app.main.insertResource(\(typeName)())" : registration
        }
    }

    private static func resourceFieldDescriptors(_ schema: AdaScriptDataSchema, typeName: String, moduleName: String) -> String {
        schema.fields
            .map { field in
                let fieldType = swiftType(field.defaultValue, moduleName: moduleName)
                return """
                    unsafe ReflectedComponentField(
                        key: \(swiftStringLiteral(field.name)),
                        label: \(swiftStringLiteral(field.name)),
                        kind: ComponentReflection.kind(for: \(fieldType).self),
                        isWritable: ComponentReflection.isWritable(\(fieldType).self),
                        accepts: { ComponentReflection.accepts($0, for: \(fieldType).self) },
                        read: { _ in nil },
                        write: { _, _ in nil },
                        readPointer: { pointer in
                            let resource = unsafe pointer.assumingMemoryBound(to: \(typeName).self)
                            return ComponentReflection.read(unsafe resource.pointee.\(field.name))
                        },
                        writePointer: { pointer, value in
                            let resource = unsafe pointer.assumingMemoryBound(to: \(typeName).self)
                            return unsafe ComponentReflection.write(value, to: &resource.pointee.\(field.name))
                        }
                    )
                """
            }
            .joined(separator: ",\n")
    }

    private static func networkFieldDescriptors(_ schema: AdaScriptDataSchema) -> String {
        schema.fields.compactMap { field -> String? in
            guard let network = field.network else {
                return nil
            }
            return """
                                NetworkFieldDescriptor(
                                    tag: \(network.tag),
                                    wireType: \(networkWireType(field.defaultValue)),
                                    replication: \(networkReplicationMode(network.mode)),
                                    interpolation: \(networkInterpolationMode(network.interpolation))
                                )
            """
        }.joined(separator: ",\n")
    }

    private static func networkAuthority(_ value: String) -> String {
        value == "host" ? ".host" : ".anyPeer"
    }

    private static func networkVisibility(_: String) -> String {
        ".allPeers"
    }

    private static func networkReplicationMode(_ value: String) -> String {
        switch value {
        case "latest": ".latest"
        case "initial_only": ".initialOnly"
        default: ".state"
        }
    }

    private static func networkInterpolationMode(_ value: String) -> String {
        switch value {
        case "linear": ".linear"
        case "custom": ".custom"
        default: ".none"
        }
    }

    private static func networkWireType(_ value: AdaScriptSchemaField.Value) -> String {
        switch value {
        case .bool: ".bool"
        case .double: ".floatingPoint"
        case .int: ".signedInteger"
        case .string: ".string"
        // Unreachable: the schema parser rejects structured values in network fields.
        case .vector, .color, .enumeration, .entity, .asset: ".string"
        }
    }

    private static func generatedTypeName(_ schema: AdaScriptDataSchema, moduleName: String) -> String {
        "__AdaScript_\(swiftIdentifier(moduleName))_\(swiftIdentifier(schema.name))"
    }

    private static func swiftIdentifier(_ value: String) -> String {
        let scalars = value.unicodeScalars.map { scalar -> String in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "_" ? String(scalar) : "_"
        }
        let result = scalars.joined()
        return result.first?.isNumber == true ? "_\(result)" : result
    }

    private static func swiftType(_ value: AdaScriptSchemaField.Value, moduleName: String) -> String {
        switch value {
        case .bool: "Bool"
        case .double: "Double"
        case .int: "Int64"
        case .string: "String"
        case .vector(let components): "Vector\(components.count)"
        case .color: "Color"
        case .enumeration(let type, _, _): generatedEnumName(type, moduleName: moduleName)
        // Entity references are integer ids (-1 is "none"); asset references are project paths.
        case .entity: "Int"
        case .asset: "String"
        }
    }

    private static func swiftDefault(_ value: AdaScriptSchemaField.Value, moduleName: String) -> String {
        switch value {
        case .bool(let value): String(value)
        case .double(let value): String(value)
        case .int(let value): String(value)
        case .string(let value): swiftStringLiteral(value)
        case .vector(let components): "Vector\(components.count)(\(components.map { String($0) }.joined(separator: ", ")))"
        case .color(let components):
            "Color(red: \(components[0]), green: \(components[1]), blue: \(components[2]), alpha: \(components[3]))"
        case .enumeration(let type, _, let selected): "\(generatedEnumName(type, moduleName: moduleName)).\(swiftCaseName(selected))"
        case .entity: "-1"
        case .asset(let path): swiftStringLiteral(path ?? "")
        }
    }

    private static func generatedEnumName(_ type: String, moduleName: String) -> String {
        "__AdaScriptEnum_\(swiftIdentifier(moduleName))_\(swiftIdentifier(type))"
    }

    private static func swiftCaseName(_ name: String) -> String {
        "`\(name)`"
    }

    /// Emits one `ReflectedEnum` per distinct script enum used by a component or resource field.
    private static func enumDeclarations(_ schemas: [AdaScriptDataSchema], moduleName: String) -> [String] {
        var seen = Set<String>()
        var declarations: [String] = []
        for schema in schemas {
            for field in schema.fields {
                guard case .enumeration(let type, let cases, _) = field.defaultValue, seen.insert(type).inserted else {
                    continue
                }
                let body = cases.map { "    case \(swiftCaseName($0))" }.joined(separator: "\n")
                declarations.append(
                    """
                    enum \(generatedEnumName(type, moduleName: moduleName)): String, Codable, Sendable, ReflectedEnum {
                    \(body)
                    }
                    """
                )
            }
        }
        return declarations
    }

    private static func relativePath(for fileURL: URL, rootURL: URL) -> String {
        let filePath = fileURL.standardizedFileURL.path
        let rootPath = rootURL.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard filePath.hasPrefix(rootPrefix) else {
            return fileURL.lastPathComponent
        }
        return String(filePath.dropFirst(rootPrefix.count))
    }

    private static func swiftStringLiteral(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22:
                result += "\\\""
            case 0x5C:
                result += "\\\\"
            case 0x0A:
                result += "\\n"
            case 0x0D:
                result += "\\r"
            case 0x09:
                result += "\\t"
            case 0x20...0x7E:
                result.unicodeScalars.append(scalar)
            default:
                result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            }
        }
        result += "\""
        return result
    }
}
