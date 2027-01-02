#if canImport(GravityAOT)
import AdaApp
@_spi(Scripting) import AdaECS
import AdaInput
import AdaMultiplayer
@_spi(Scripting) import AdaScene
import AdaScriptCompilerCore
import AdaTilemap
import AdaUtils
import Foundation
@_spi(Scripting) import GravityAOT

/// Installs statically linked AOT module metadata and native callbacks into the
/// existing ECS scheduler. Compilation and foreign-runtime ownership stay in Gravity.
public final class AdaScriptNativePlugin: Plugin, @unchecked Sendable {
    public let name: String
    public var pluginIdentifier: String { "AdaScripting.Native.\(name)" }
    public var diagnostics: [String] { recorder.messages }
    @_spi(Scripting) public var lifetimeStatistics: [String: Int] { recorder.lifetimes?.statistics ?? [:] }
    /// Explicit development retry after correcting a failed lifetime precondition.
    @_spi(Scripting)
    public func retryLifetimeSystem(_ identifier: String, in world: World) {
        recorder.lifetimes?.retrySystem(identifier, in: world)
    }
    public var componentDescriptors: [RuntimeComponentDescriptor] { metadata.components }
    public var preloadedTileMaps: [String: TileMap] { assets.tileMaps }
    private let module: NativeModule
    private let metadata: NativeMetadata
    private let interfaceSources: [AdaScriptSource]
    @MainActor private var interfaceRegistry: AdaScriptInterfaceRegistry?
    private let recorder: NativeDiagnostics
    private let assets = NativeAssetStore()
    private let asyncRegistry = NativeAsyncRegistry()
    private let preloadedAssets: [String]
    @MainActor private var loadingTask: Task<Void, Never>?

    public init(module: NativeModule, name: String, sources: [AdaScriptSource] = [], startupSystemIdentifier: String? = nil, preloadedAssets: [String] = []) throws {
        self.module = module
        recorder = NativeDiagnostics(module: module)
        self.preloadedAssets = preloadedAssets
        self.interfaceSources = sources
        self.name = name
        metadata = try NativeMetadata(module: module, sources: sources, startupSystemIdentifier: startupSystemIdentifier)
    }

    /// Validates component/resource bindings without installing schedulers or
    /// changing global scriptable registrations. Used by Editor before publishing.
    @MainActor
    public func validateBindings() throws {
        let world = World(name: "Native AdaScript binding validation")
        for descriptor in metadata.components { world.registerRuntimeComponent(descriptor) }
        for plan in metadata.plans {
            _ = try prepareQueries(for: plan, world: world)
            for resource in plan.resources { _ = try prepareResource(resource) }
        }
        try validateNativeScriptableBindings(module: module, metadata: metadata, world: world, recorder: recorder)
    }

    @MainActor
    public func setup(in app: borrowing AppWorlds) {
        let interfaces = app.adaScriptInterfaces
        let analysis = AdaScriptSwiftProtocolAnalyzer.analyze(sources: interfaceSources, contracts: interfaces.contracts)
        guard analysis.diagnostics.isEmpty else {
            recorder.append(AdaScriptSwiftProtocolValidationError(diagnostics: analysis.diagnostics).description)
            return
        }
        do {
            try validateInterfaces(analysis.conformances, contracts: interfaces.contracts)
            interfaceRegistry = interfaces
            _ = try AdaScriptUIActionDeclarations.parse(sources: interfaceSources)
            for type in metadata.scriptables {
                try validateNativeUIActions(on: type)
            }
            if !preloadedAssets.isEmpty {
                assets.beginPreloading()
                loadingTask = Task {
                    defer { assets.finishPreloading() }
                    do { try await assets.preload(paths: preloadedAssets) } catch { recorder.append("Native asset preload failed: \(error)") }
                }
            }
            for descriptor in metadata.components { app.main.registerRuntimeComponent(descriptor) }
            var resources = app.main.getResource(AdaScriptNativeResources.self) ?? AdaScriptNativeResources()
            for schema in metadata.resources.values where schema.autoInsert && resources.values[schema.identifier] == nil {
                resources.values[schema.identifier] = schema.defaults
            }
            app.main.insertResource(resources)
            let asyncRegistry = NativeAsyncRegistry(parent: self.asyncRegistry)
            try asyncRegistry.bind(to: app.main.simulationLifetime)
            app.main.getResource(SceneNavigator.self)?.onSceneWillReplace { [weak asyncRegistry] in
                asyncRegistry?.cancelAll(stopOwners: false)
            }
            try installNetwork(in: app)
            let systems = try metadata.plans.map { plan in
                let asyncRuntime = NativeAsyncRuntime(module: module, registry: asyncRegistry)
                return NativeECSSystem(
                    module: module,
                    instance: try module.makeInstance(type: plan.className, globals: asyncRuntime.globals),
                    plan: plan,
                    plugin: name,
                    queries: try prepareQueries(for: plan, world: app.main),
                    resources: try plan.resources.map(prepareResource),
                    recorder: recorder,
                    commands: Commands(entities: app.main.entities, commandsQueue: app.main.commandQueue),
                    components: metadata.components,
                    networkSchemas: metadata.networkCommands,
                    assets: assets,
                    asyncRuntime: asyncRuntime
                )
            }
            try registerNativeScriptables(module: module, metadata: metadata, world: app.main, recorder: recorder, asyncRegistry: asyncRegistry)
            for system in systems { app.main.schedulers.addSystem(system, for: system.scheduler) }
        } catch {
            recorder.append("Unable to install native AdaScript '\(name)': \(error)")
        }
    }

    @MainActor
    public func destroy(for _: borrowing AppWorlds) {
        asyncRegistry.cancelAll()
        loadingTask?.cancel()
        loadingTask = nil
        recorder.disable()
        recorder.lifetimes?.stop()
        interfaceRegistry = nil
    }

    @MainActor
    public func makeInterface<Adapter>(
        _ descriptor: AdaScriptInterfaceDescriptor<Adapter>, implementation id: String
    ) throws -> Adapter {
        guard let interfaceRegistry, let registered = interfaceRegistry.descriptor(matching: descriptor) else {
            throw AdaScriptInterfaceError.unavailable(descriptor.contract.id)
        }
        let analysis = AdaScriptSwiftProtocolAnalyzer.analyze(sources: interfaceSources, contracts: interfaceRegistry.contracts)
        guard analysis.diagnostics.isEmpty else {
            throw AdaScriptInterfaceError.execution(analysis.diagnostics.map { issue in
                "\(issue.path):\(issue.range.start.line + 1): \(issue.message)"
            })
        }
        guard let definition = analysis.conformances.first(where: { $0.id == id && $0.protocolID == descriptor.contract.id }) else {
            throw AdaScriptInterfaceError.unavailable(id)
        }
        try validateInterfaces([definition], contracts: [descriptor.contract])
        let instance = try module.makeInstance(type: definition.className, globals: NativeConditions.game.globals)
        let methods = Set(descriptor.contract.methods.map(\.name))
        let recorder = recorder
        let module = module
        return registered.makeAdapter(AdaScriptInterfaceInvocation(
            definition: definition,
            invoke: { method, arguments in
                guard recorder.isActive, methods.contains(method) else { throw AdaScriptInterfaceError.unavailable(id) }
                do {
                    let result = try module.invoke(instance, method: method, arguments: arguments.map(\.nativeValue), globals: NativeConditions.game.globals)
                    return try Self.interfaceResult(result)
                } catch {
                    let context = "\(definition.sourcePath):\(definition.range.start.line + 1): Swift interface '\(id).\(method)'"
                    throw AdaScriptInterfaceError.execution([context, String(describing: error)])
                }
            },
            release: {}
        ))
    }

    private func validateInterfaces(_ conformances: [AdaScriptSwiftConformance], contracts: [AdaScriptSwiftProtocol]) throws {
        for definition in conformances {
            guard let contract = contracts.first(where: { $0.id == definition.protocolID }),
                let type = module.types.first(where: { $0.name == definition.className }), !type.isStruct,
                type.declaration.attributes.contains(where: {
                    $0.name == "implements" && $0.positional.first?.string == definition.protocolID && $0.argument("id")?.string == definition.id
                }), contract.methods.allSatisfy({ requirement in
                    type.methods.contains { method in
                        method.name == requirement.name && method.parameters.map(\.name) == requirement.parameters.map(\.name)
                    }
                }) else {
                let location = "\(definition.sourcePath):\(definition.range.start.line + 1)"
                throw AdaScriptInterfaceError.execution([
                    "\(location): Compiled AdaScript module does not match Swift interface implementation '\(definition.id)'"
                ])
            }
        }
    }

    private static func interfaceResult(_ value: NativeValue) throws -> ReflectedFieldValue {
        switch value {
        case .null: return .null
        case let .boolean(value): return .bool(value)
        case let .integer(value):
            if let integer = Int(exactly: value) { return .int(integer) }
            throw AdaScriptInterfaceError.invalidResult("Int")
        case let .double(value): return .double(value)
        case let .string(value): return .string(value)
        case let .list(value): return .array(try value.map(Self.interfaceResult))
        default: throw AdaScriptInterfaceError.invalidResult("AdaScript interface")
        }
    }

    @MainActor
    public func isLoaded(in _: borrowing AppWorlds) -> Bool { assets.isLoaded }

    @MainActor
    private func installNetwork(in app: borrowing AppWorlds) throws {
        let replicated = metadata.dataSchemas.filter { $0.replication != nil }
        guard !metadata.networkCommands.isEmpty || !replicated.isEmpty else {
            return
        }
        guard app.getResource(MultiplayerRegistry.self) != nil else {
            throw AdaScriptError.invalidManifest("Native networking requires MultiplayerPlugin")
        }
        for schema in replicated {
            guard let descriptor = metadata.components.first(where: { $0.stableID == schema.id }) else {
                throw AdaScriptError.invalidManifest("Missing native replicated component '\(schema.name)'")
            }
            let indices = Dictionary(
                uniqueKeysWithValues: schema.fields.enumerated().compactMap { index, field in
                    field.network.map { ($0.tag, index) }
                }
            )
            app.registerReplicatedRuntimeComponent(descriptor, schema: try AdaScriptNetworkBridge.descriptor(for: schema), fieldIndices: indices)
        }
        for command in metadata.networkCommands {
            app.registerAdaScriptNetworkCommand(
                name: command.name,
                schema: try AdaScriptNetworkBridge.descriptor(for: command),
                fieldNames: Dictionary(uniqueKeysWithValues: command.fields.compactMap { field in field.network.map { ($0.tag, field.name) } }),
                orderedTags: command.fields.compactMap(\.network?.tag)
            )
        }
    }

    private func prepareQueries(for plan: AnnotatedSystemPlan, world: World) throws -> [PreparedAnnotatedQuery] {
        let declared = try AdaScriptPlugin.declaredQueryAccess(for: plan, world: world)
        return try plan.queries.enumerated().map {
            try AdaScriptPlugin.prepareQuery($0.element, systemIdentifier: plan.identifier, queryIndex: $0.offset, world: world, declaredAccess: declared)
        }
    }

    private func prepareResource(_ plan: AnnotatedResourcePlan) throws -> NativePreparedResource {
        if plan.resourceName == "Input" {
            return NativePreparedResource(propertyName: plan.propertyName, optional: plan.isOptional, storage: .input(Res<Input?>()))
        }
        if let schema = metadata.resources[plan.resourceName] {
            return NativePreparedResource(
                propertyName: plan.propertyName,
                optional: plan.isOptional,
                storage: .compiled(ResMut<AdaScriptNativeResources>(), schema)
            )
        }
        guard let type = RuntimeTypeRegistry.resourceType(named: plan.resourceName),
            let fields = RuntimeResourceReflectionRegistry.descriptor(for: type)?.fields
        else {
            throw AdaScriptError.unknownResource(system: name, resource: plan.resourceName)
        }
        return NativePreparedResource(
            propertyName: plan.propertyName,
            optional: plan.isOptional,
            storage: .reflected(
                DynamicResource(resourceType: type, isOptional: plan.isOptional, writable: true),
                Dictionary(uniqueKeysWithValues: fields.map { ($0.key, $0) })
            )
        )
    }
}

/// Scheduler workers and lifecycle callbacks append diagnostics through one lock.
final class NativeDiagnostics: @unchecked Sendable {
    let lifetimes: AdaScriptLifetimeHost?

    init(module: NativeModule? = nil) {
        lifetimes = module.flatMap { $0.usesLifetimeRegions ? AdaScriptLifetimeHost(module: $0) : nil }
    }

    private let lock = NSLock()
    private var storage: [String] = []
    private var active = true
    var messages: [String] { lock.withLock { storage } }
    var isActive: Bool { lock.withLock { active } }
    func disable() { lock.withLock { active = false } }
    // Swift's default enum reflection quotes and escapes the Optional payload.
    // Keep source paths and original declaration names verbatim for the editor.
    func message(for error: Error) -> String {
        if case let NativeRuntimeError.runtime(_, detail?) = error, detail.hasPrefix("lifetime.") {
            return detail
        }
        return String(describing: error)
    }

    func append(_ message: String) {
        lock.withLock { if storage.count < 100 { storage.append(message) } }
        RuntimeLogStore.shared.append(level: "error", label: "AdaScript", message: message)
    }
}

private struct NativeECSSystem: System {
    private let regionAccess = ResMut<AdaScriptVMExecution?>()
    private let deltaTime = Res<DeltaTime?>()
    private let module: NativeModule?
    private let instance: NativeInstance?
    private let plan: AnnotatedSystemPlan?
    private let plugin: String
    private let nativeQueries: [PreparedAnnotatedQuery]
    private let nativeResources: [NativePreparedResource]
    private let recorder: NativeDiagnostics?
    private let commands: Commands
    private let navigator = Res<SceneNavigator?>()
    @Res<Decal3DCommands?> private var decalCommands
    private let network: ResMut<AdaScriptNetworkRuntime>?
    private let components: [RuntimeComponentDescriptor]
    private let networkSchemas: [AdaScriptNetworkCommandSchema]
    private let assets: NativeAssetStore
    private let asyncRuntime: NativeAsyncRuntime?
    var scheduler: SchedulerName { plan?.scheduler ?? .update }
    var systemIdentifier: String { Self.identifier(plugin: plugin, system: plan?.identifier ?? "Unconfigured") }
    var systemDependencies: [SystemDependency] {
        plan?.dependencies.map {
            switch $0 {
            case .before(let id): .before(Self.identifier(plugin: plugin, system: id))
            case .after(let id): .after(Self.identifier(plugin: plugin, system: id))
            case .afterIfPresent(let id): .afterIfPresent(Self.identifier(plugin: plugin, system: id))
            }
        } ?? []
    }
    var queries: SystemQueries {
        SystemQueries(
            queries: nativeQueries.map { $0.query as any SystemParameter } + nativeResources.map(\.parameter) + [deltaTime, commands, navigator, _decalCommands]
                + (network.map { [$0 as any SystemParameter] } ?? [])
                + (recorder?.lifetimes == nil ? [] : [regionAccess as any SystemParameter])
        )
    }
    init(world: World) {
        module = nil
        instance = nil
        plan = nil
        plugin = "Unconfigured"
        nativeQueries = []
        nativeResources = []
        recorder = nil
        commands = Commands(entities: world.entities, commandsQueue: world.commandQueue)
        components = []
        networkSchemas = []
        network = nil
        assets = NativeAssetStore()
        asyncRuntime = nil
    }
    init(
        module: NativeModule,
        instance: NativeInstance,
        plan: AnnotatedSystemPlan,
        plugin: String,
        queries: [PreparedAnnotatedQuery],
        resources: [NativePreparedResource],
        recorder: NativeDiagnostics,
        commands: Commands,
        components: [RuntimeComponentDescriptor],
        networkSchemas: [AdaScriptNetworkCommandSchema],
        assets: NativeAssetStore,
        asyncRuntime: NativeAsyncRuntime
    ) {
        self.module = module
        self.instance = instance
        self.plan = plan
        self.plugin = plugin
        nativeQueries = queries
        nativeResources = resources
        self.recorder = recorder
        self.commands = commands
        self.components = components
        self.networkSchemas = networkSchemas
        self.network = networkSchemas.isEmpty ? nil : ResMut<AdaScriptNetworkRuntime>()
        self.assets = assets
        self.asyncRuntime = asyncRuntime
    }
    static func identifier(plugin: String, system: String) -> String {
        "AdaScripting.NativeSystem.\(plugin.utf8.count):\(plugin)\(system.utf8.count):\(system)"
    }
    func update(context: UpdateContext) async {
        guard let module, let instance, let plan, let recorder, recorder.isActive else {
            return
        }
        let scope = NativeCallbackScope()
        defer { scope.isActive = false }
        do {
            var bindings: [String: NativeValue] = [:]
            for query in nativeQueries { bindings[query.propertyName] = .host(NativeQueryHost(query: query, scope: scope)) }
            for resource in nativeResources { bindings[resource.propertyName] = try resource.bridge(scope: scope) }
            for remote in plan.remoteCommands {
                bindings[remote.propertyName] = .host(NativeRemoteCommandsHost(
                    payloads: network?.wrappedValue.commands(named: remote.commandName) ?? [], scope: scope
                ))
            }
            let world = NativeWorldHost(
                scope: scope,
                commands: commands,
                navigator: navigator.wrappedValue,
                components: components,
                module: module,
                decals: decalCommands
            )
            let assetHost = NativeAssetsHost(store: assets, scope: scope, asyncRuntime: asyncRuntime)
            let networkHost = NativeNetworkHost(runtime: network, schemas: networkSchemas, module: module, scope: scope)
            let globals: [String: NativeValue] = (asyncRuntime?.globals ?? [:]).merging([
                "Assets": .host(assetHost), "__adaAssets": .host(assetHost), "multiplayer": .host(networkHost),
                "__adaComponentFactory": .host(NativeComponentFactory(scope: scope, components: components)),
                "__adaNetworkFactory": .host(NativeNetworkFactory(schemas: networkSchemas, scope: scope)),
            ]) { _, host in host }
            try recorder.lifetimes.withLifetimeSystem(in: context.world, phase: plan.identifier) {
                try asyncRuntime?.bind(to: context.world.simulationLifetime)
                asyncRuntime?.advance(deltaTime: Double(deltaTime.wrappedValue?.deltaTime ?? 0))
                asyncRuntime?.resume(receiver: instance, bindings: bindings, globals: globals, recorder: recorder)
                for rpc in plan.rpcMethods {
                    for payload in network?.wrappedValue.commands(named: rpc.commandName) ?? [] {
                        let values = rpc.fieldNames.map { payload.values[$0]?.nativeValue ?? .null }
                        let method = module.types.first(where: { $0.name == plan.className })?.methods.first(where: { $0.name == rpc.commandName })
                        let args = method?.parameters.first?.name == "source" ? [NativeValue.string(payload.source)] + values : values
                        let value = try module.invoke(instance, method: rpc.commandName, arguments: args, bindings: bindings, globals: globals)
                        try asyncRuntime?.adopt(value)
                        scope.endEntry()
                        world.commit()
                    }
                }
                let value = try module.invoke(
                    instance,
                    method: "update",
                    arguments: [
                        .host(NativeSystemContext(scope: scope, deltaTime: Double(deltaTime.wrappedValue?.deltaTime ?? 0), world: world, assets: assetHost))
                    ],
                    bindings: bindings,
                    globals: globals
                )
                try asyncRuntime?.adopt(value)
                world.commit()
                return true
            }
        } catch {
            let detail = recorder.message(for: error)
            recorder.append("Native AdaScript system '\(plan.identifier)' in \(context.world.name ?? "world") failed: \(detail)")
        }
    }
}
#endif
