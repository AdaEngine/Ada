@_spi(Internal) import AdaApp
import AdaEngine
import AdaScriptCompilerCore
import Foundation

struct EditorScriptableObjectDescriptor: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        var name: String
        var defaultValue: EditorSceneValue
        var kind: EditorComponentFieldKind
        var groupPath: [String] = []
    }

    var fields: [Field]
    var identifier: String
    var name: String
    var requiredComponentTypeNames: [String]
    var sourcePath: String
    var version: Int
    var uiActions: [String: Int] = [:]
}

struct EditorScenePlayRuntime: Sendable {
    var moduleName: String
    var schemas: [AdaScriptObjectSchema]
    var sources: [AdaScriptSource]
    var startupSystemIdentifier: String?
    var inputActions: [InputAction] = []
    var buildContext: AdaScriptBuildContext = .init()

    @MainActor
    func install(in app: inout AppWorlds) throws {
        if app.main.getResource(Input.self) != nil {
            try app.main.getRefResource(Input.self).wrappedValue.setInputActions(inputActions)
        }
        try RuntimeLogStore.$currentSource.withValue("Game") {
            try registerScriptableObjects()
            if let plugin = try makeScriptPlugin() {
                app.addPlugin(plugin)
            }
        }
    }

    @MainActor
    func registerScriptableObjects() throws {
        // Scenes name script @component structs by stable ID; the loader resolves them through this store, so Play,
        // mobile validation and the agent simulation must fill it even when no editor window opened the project.
        EditorScriptComponentStore.shared.replace(with: EditorScriptComponentCatalog.makeComponents(from: (try? AdaScriptSchemaParser.parse(sources: sources)) ?? []))
        let unregisteredSchemas = schemas.filter {
            ScriptableObjectRegistry.descriptor(named: $0.identifier) == nil
        }
        try AdaScriptObjectRegistration.register(
            schemas: unregisteredSchemas,
            sources: sources,
            moduleName: moduleName,
            context: buildContext
        )
    }

    @MainActor
    func makeScriptableCatalog(nativeExtensions: AdaScriptNativeExtensionSession? = nil) throws -> AdaScriptObjectCatalog {
        EditorScriptComponentStore.shared.replace(with: EditorScriptComponentCatalog.makeComponents(from: try AdaScriptSchemaParser.parse(sources: sources)))
        return try AdaScriptObjectCatalog(schemas: schemas, sources: sources, nativeExtensions: nativeExtensions, context: buildContext)
    }

    func makeScriptPlugin(nativeExtensions: AdaScriptNativeExtensionSession? = nil) throws -> AdaScriptPlugin? {
        return try AdaScriptPlugin(
            sources: sources,
            name: moduleName,
            startupSystemIdentifier: startupSystemIdentifier,
            nativeExtensions: nativeExtensions,
            context: buildContext
        )
    }
}

enum EditorScriptableObjectCatalogLoader {
    struct LibraryLoadError: LocalizedError {
        let cause: any Error
        var errorDescription: String? { cause.localizedDescription }
    }

    struct Result: Sendable {
        var dataComponents: [EditorScriptDataComponent] = []
        var descriptors: [EditorScriptableObjectDescriptor]
        var playRuntime: EditorScenePlayRuntime
    }

    static func load(
        project: AdaProject,
        at projectURL: URL,
        fileManager: FileManager = .default,
        context: AdaScriptBuildContext? = nil,
        report: (AdaScriptConditionDiagnostic) -> Void = { _ in }
    ) throws -> Result {
        let context = context ?? project.scriptContext()
        let authored = try EditorAdaScriptProjectBuilder(fileManager: fileManager).authoredSources(project: project, at: projectURL)
        let libraries: [AdaScriptSource]
        do {
            libraries = try AdaScriptLibraryLock.load(at: projectURL).loadSources(at: projectURL)
        } catch {
            throw LibraryLoadError(cause: error)
        }
        let selection = try AdaScriptConditionalCompilation(sources: authored + libraries, context: context)
        try AdaScriptAvailability.validate(selection, target: context.target, report: report)
        let sources = try AdaScriptContractReport.prepare(selection.sources, mode: project.build.adaScriptContracts)
        return try makeResult(project: project, sources: sources, context: context)
    }

    static func makeResult(
        project: AdaProject, sources: [AdaScriptSource], context: AdaScriptBuildContext? = nil
    ) throws -> Result {
        let schemas = try AdaScriptSchemaParser.parseScriptables(sources: sources)
        let componentDescriptors = EditorComponentRegistry.descriptors
        let uiActions = AdaScriptUIActionDeclarations.analyze(sources: sources).actions
        return Result(
            dataComponents: EditorScriptComponentCatalog.makeComponents(from: try AdaScriptSchemaParser.parse(sources: sources)),
            descriptors: schemas.map { schema in
                var descriptor = makeEditorDescriptor(schema, componentDescriptors: componentDescriptors)
                descriptor.uiActions = uiActions[schema.name] ?? [:]
                return descriptor
            }.sorted { $0.name < $1.name },
            playRuntime: EditorScenePlayRuntime(
                moduleName: project.runtime.moduleName,
                schemas: schemas.map(makeRuntimeSchema),
                sources: sources,
                startupSystemIdentifier: project.runtime.entry.startupSystem,
                inputActions: project.inputActions,
                buildContext: context ?? project.scriptContext()
            )
        )
    }

    private static func makeEditorDescriptor(_ schema: AdaScriptableSchema, componentDescriptors: [EditorComponentDescriptor]) -> EditorScriptableObjectDescriptor {
        EditorScriptableObjectDescriptor(
            fields: schema.fields.map {
                EditorScriptableObjectDescriptor.Field(
                    name: $0.name,
                    defaultValue: $0.defaultValue.editorSceneValue,
                    kind: $0.defaultValue.editorFieldKind,
                    groupPath: $0.groupPath
                )
            },
            identifier: schema.id,
            name: schema.name,
            requiredComponentTypeNames: schema.bindings.compactMap { binding in
                if case .component(required: true) = binding.kind {
                    return componentDescriptors.first { descriptor in
                        descriptor.typeName == binding.typeName
                            || descriptor.displayName == binding.typeName
                            || descriptor.typeName.hasSuffix(".\(binding.typeName)")
                    }?
                    .typeName ?? binding.typeName
                }
                return nil
            },
            sourcePath: schema.sourcePath,
            version: schema.version
        )
    }

    private static func makeRuntimeSchema(_ schema: AdaScriptableSchema) -> AdaScriptObjectSchema {
        AdaScriptObjectSchema(
            identifier: schema.id,
            className: schema.name,
            version: schema.version,
            aliases: schema.aliases,
            bindings: schema.bindings.map { binding in
                let kind: AdaScriptObjectBinding.Kind =
                    switch binding.kind {
                    case let .component(required): .component(required: required)
                    case let .resource(optional): .resource(optional: optional)
                    }
                return AdaScriptObjectBinding(
                    kind: kind,
                    propertyName: binding.propertyName,
                    typeName: binding.typeName
                )
            },
            fields: Dictionary(
                uniqueKeysWithValues: schema.fields.map {
                    ($0.name, $0.defaultValue.reflectedValue)
                }
            )
        )
    }
}

/// Each game owns its scriptable VM and factories; stopping it removes only its scope.
struct EditorProjectScriptObjectsPlugin: Plugin {
    let catalog: AdaScriptObjectCatalog

    @MainActor
    func setup(in app: borrowing AppWorlds) {
        do {
            try ScriptableObjectRegistry.install(catalog.descriptors, in: app.executionID)
            app.main.insertResource(EditorProjectScriptObjectsScope(id: app.executionID))
            app.withExecutionContext { ScriptableObjectPlugin().setup(in: app) }
        } catch {
            RuntimeLogStore.shared.append(level: "error", label: "AdaScript", message: error.localizedDescription)
        }
    }

    func destroy(for app: borrowing AppWorlds) { ScriptableObjectRegistry.removeScope(app.executionID) }
}

/// World storage owns the scope even when the embedded host releases it without calling Plugin.destroy.
private final class EditorProjectScriptObjectsScope: Resource, Sendable {
    private let id: UUID

    init(id: UUID) { self.id = id }

    deinit { ScriptableObjectRegistry.removeScope(id) }
}
