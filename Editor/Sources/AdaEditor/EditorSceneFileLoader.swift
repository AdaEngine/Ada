@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import AdaSpine
import Foundation

struct EditorSessionSceneAssets: Resource {
    let root: URL

    @TaskLocal static var activeRoot: URL?

    static func permits(_ url: URL) -> Bool {
        guard let activeRoot else {
            return true
        }
        let scope = activeRoot.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let path = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return path.count > scope.count && path.starts(with: scope)
    }

    static func assetPath(_ path: String) throws -> String {
        guard let activeRoot, !path.hasPrefix("@res://") else {
            return path
        }
        let pieces = path.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        guard let file = pieces.first, !file.isEmpty else { throw EditorSessionError.invalidData }
        let url = URL(fileURLWithPath: String(file)).resolvingSymlinksInPath().standardizedFileURL
        let scope = activeRoot.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let components = url.pathComponents
        guard components.count > scope.count, components.starts(with: scope) else { throw EditorSessionError.invalidData }
        let relative = components.dropFirst(scope.count).joined(separator: "/")
        let query = pieces.count == 2 ? "#" + pieces[1] : ""
        return "@res://" + relative + query
    }
}

struct EditorSceneLoadSummary: Equatable, Sendable {
    var entityCount: Int
    var warnings: [String]

    static let empty = Self(entityCount: 0, warnings: [])
}

struct EditorSceneRuntimeLoadResult: Equatable, Sendable {
    var entityCount: Int
    var warnings: [String]
    var entitiesByEditorID: [String: Entity.ID]
    var editorIDsByEntityID: [Entity.ID: String]
    var csgTargets: [String: EditorCSGScene.PreviewTarget] = [:]
    var identityNamespace = ""
    var assetPathsByEditorID: [String: Set<String>] = [:]
    var warningsByEditorID: [String: [String]] = [:]

    mutating func removePreviewEntity(_ id: String, runtimeIDs: Set<Entity.ID>) {
        entitiesByEditorID[id] = nil
        for runtimeID in runtimeIDs { editorIDsByEntityID[runtimeID] = nil }
        csgTargets = csgTargets.filter { !runtimeIDs.contains($0.value.entityID) }
        assetPathsByEditorID[id] = nil
        warningsByEditorID[id] = nil
    }

    mutating func mergePreviewEntity(_ local: Self, id: String, preparationWarning: String?) {
        entitiesByEditorID.merge(local.entitiesByEditorID, uniquingKeysWith: { _, next in next })
        editorIDsByEntityID.merge(local.editorIDsByEntityID, uniquingKeysWith: { _, next in next })
        csgTargets.merge(local.csgTargets, uniquingKeysWith: { _, next in next })
        assetPathsByEditorID[id] = local.assetPathsByEditorID[id]
        let failures = local.warnings + (preparationWarning.map { [$0] } ?? [])
        if !failures.isEmpty { warningsByEditorID[id] = failures }
    }

    static let empty = Self(entityCount: 0, warnings: [], entitiesByEditorID: [:], editorIDsByEntityID: [:])
}

/// All authored entities have already spawned in this world. Group the
/// edges in first-touch order so a wide parent replaces its ordered set
/// once. Existing children, including generated model nodes, come first.
private struct EditorSceneParentLinks {
    struct Change {
        let entity: Entity
        var parent: Entity.ID?
        var children: [Entity.ID] = []

        func apply() {
            var relation = entity.components[RelationshipComponent.self] ?? RelationshipComponent()
            if let parent { relation.parent = parent }
            for child in children { _ = relation.children.unordered.insert(child) }
            entity.components[RelationshipComponent.self] = relation
        }
    }

    private var indices: [Entity.ID: Int] = [:]
    private(set) var changes: [Change] = []

    mutating func connect(_ child: Entity, to parent: Entity) {
        let childIndex = index(of: child)
        let parentIndex = index(of: parent)
        changes[childIndex].parent = parent.id
        changes[parentIndex].children.append(child.id)
    }

    private mutating func index(of entity: Entity) -> Int {
        if let index = indices[entity.id] {
            return index
        }
        let index = changes.count
        indices[entity.id] = index
        changes.append(Change(entity: entity))
        return index
    }
}

enum EditorSceneFileLoader {
    static func summary(from content: String) -> EditorSceneLoadSummary {
        do {
            let sceneModel = try EditorSceneModel.decode(from: content)
            return EditorSceneLoadSummary(entityCount: sceneModel.entities.count, warnings: [])
        } catch {
            return EditorSceneLoadSummary(entityCount: 0, warnings: [error.localizedDescription])
        }
    }

    static func model(from content: String) -> EditorSceneModel? {
        try? EditorSceneModel.decode(from: content)
    }

    @discardableResult
    @MainActor
    static func load(
        content: String,
        into world: World,
        loadsScriptableObjects: Bool = true,
        loadsPhysicsBodies: Bool = true,
        sourceURL: URL? = nil,
        resourceRootURL: URL? = nil
    ) -> EditorSceneRuntimeLoadResult {
        do {
            registerEditorSceneComponents(loadsScriptableObjects: loadsScriptableObjects)
            let sceneModel = try EditorSceneModel.decode(from: content)
            let sourceURL = sourceURL?.resolvingSymlinksInPath().standardizedFileURL
            return load(
                model: sceneModel,
                into: world,
                loadsScriptableObjects: loadsScriptableObjects,
                loadsPhysicsBodies: loadsPhysicsBodies,
                sourceURL: sourceURL,
                resourceRootURL: resourceRootURL
            )
        } catch {
            return .emptyWithWarnings([error.localizedDescription])
        }
    }

    @discardableResult
    @MainActor
    static func load(
        model sceneModel: EditorSceneModel,
        into world: World,
        loadsScriptableObjects: Bool = true,
        loadsPhysicsBodies: Bool = true,
        sourceURL: URL? = nil,
        resourceRootURL: URL? = nil
    ) -> EditorSceneRuntimeLoadResult {
        registerEditorSceneComponents(loadsScriptableObjects: loadsScriptableObjects)
        let sourceURL = sourceURL?.resolvingSymlinksInPath().standardizedFileURL
        var assets = world.getResource(EditorSceneAssetCache.self) ?? EditorSceneAssetCache()
        assets.beginLoad()
        defer {
            assets.finishLoad()
            world.insertResource(assets)
        }
        return ShaderGraphResourceScope.$rootPath.withValue(resourceRootURL?.path) {
            instantiate(
                sceneModel,
                in: world,
                loadsScriptableObjects: loadsScriptableObjects,
                loadsPhysicsBodies: loadsPhysicsBodies,
                sourceURL: sourceURL,
                resourceRootURL: resourceRootURL,
                parentEntity: nil,
                idPrefix: "",
                ancestry: sourceURL.map { Set([$0]) } ?? [],
                assets: &assets
            )
        }
    }

    @MainActor
    static func loadPreviewEntity(
        _ entity: EditorSceneEntity,
        model: EditorSceneModel,
        clips: [EditorAnimationClip],
        in world: World,
        sourceURL: URL?,
        resourceRootURL: URL?,
        loadsPhysicsBodies: Bool,
        identityNamespace: String,
        assets: inout EditorSceneAssetCache
    ) -> EditorSceneRuntimeLoadResult {
        var scope = model
        var detached = entity
        detached.parent = nil
        scope.entities = [detached]
        scope.animations = clips
        let sourceURL = sourceURL?.resolvingSymlinksInPath().standardizedFileURL
        let state = Instantiation(
            scope,
            world: world,
            loadsScriptableObjects: false,
            loadsPhysicsBodies: loadsPhysicsBodies,
            sourceURL: sourceURL,
            resourceRootURL: resourceRootURL,
            parentEntity: nil,
            idPrefix: "",
            ancestry: sourceURL.map { Set([$0]) } ?? [],
            assets: assets,
            identityNamespace: identityNamespace
        )
        defer { assets = state.assets }
        return ShaderGraphResourceScope.$rootPath.withValue(resourceRootURL?.path) {
            state.instantiateEntity(detached)
            return state.finish()
        }
    }

    @MainActor
    static func resolvedComponentPayload(
        typeName: String, payload: EditorComponentPayload, sourceURL: URL?, resourceRootURL: URL?
    ) throws -> EditorComponentPayload {
        var models = EditorModelResource.Batch(sourceURL: sourceURL, resourceRootURL: resourceRootURL)
        return try resolvedComponentPayload(typeName: typeName, payload: payload, models: &models)
    }

    @MainActor
    private static func resolvedComponentPayload(
        typeName: String, payload: EditorComponentPayload, models: inout EditorModelResource.Batch
    ) throws -> EditorComponentPayload {
        let sourceURL = models.sourceURL
        let resourceRootURL = models.resourceRootURL
        var resolvedPayload = payload
        if typeName == EditorBuiltInComponentType.environment3D {
            let lutPath = ["postProcess", "colorGrading", "lut"]
            var root = EditorSceneValue.object(resolvedPayload)
            if case let .string(reference)? = root.value(at: lutPath[...]), !reference.isEmpty {
                let fileExtension = URL(fileURLWithPath: reference).pathExtension
                guard ["png", "tga", "jpg", "jpeg", "hdr", "tex"].contains(fileExtension.lowercased()),
                    let url = resolveTileMapReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: fileExtension) else {
                    throw AssetError.message(L10n.text("LUT must be a texture inside project assets."))
                }
                root.setValue(.string(url.path), at: lutPath[...])
                if case let .object(updated) = root { resolvedPayload = updated }
            }
        }
        if typeName == EditorBuiltInComponentType.spineSource, let reference = payload["source"]?.stringValue, !reference.isEmpty {
            resolvedPayload["source"] = .string(try EditorSpineResource.resolve(reference, sourceURL: sourceURL, resourceRootURL: resourceRootURL).path)
        }
        if typeName == EditorBuiltInComponentType.particleEmitter,
            let reference = payload["effect"]?.stringValue, !reference.isEmpty {
            guard let url = resolveTileMapReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "particles"),
                url.pathExtension.lowercased() == "particles" else {
                throw AssetError.message("Particle effect must be a .particles resource inside project assets.")
            }
            resolvedPayload["effect"] = .string(url.path)
        }
        if typeName == EditorBuiltInComponentType.spriteAnimator,
            let reference = payload["animations"]?.stringValue, !reference.isEmpty {
            guard let url = resolveTileMapReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "spriteanim"),
                url.pathExtension.lowercased() == "spriteanim" else {
                throw AssetError.message("Sprite animation must be a .spriteanim resource inside project assets.")
            }
            resolvedPayload["animations"] = .string(url.path)
        }
        if typeName == EditorBuiltInComponentType.environment3D,
            let reference = payload["imageBasedLightingSource"]?.stringValue, reference.hasPrefix("@res://"), let resourceRootURL {
            let url = resourceRootURL.appendingPathComponent(String(reference.dropFirst(7))).resolvingSymlinksInPath().standardizedFileURL
            let root = resourceRootURL.resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(root.path + "/"), url.pathExtension == "ibl" else {
                throw AssetError.message("Environment must be an IBL asset inside project assets.")
            }
            resolvedPayload["imageBasedLightingSource"] = .string(url.path)
        }
        if typeName == EditorBuiltInComponentType.terrain3DSource, let reference = payload["source"]?.stringValue, !reference.isEmpty {
            resolvedPayload["source"] = .string(try EditorTerrainResource.resolve(reference, sourceURL: sourceURL, resourceRootURL: resourceRootURL).path)
        }
        if typeName == EditorBuiltInComponentType.model3DSource, let reference = payload["source"]?.stringValue, !reference.isEmpty {
            resolvedPayload["source"] = .string(try models.resolve(reference).path)
            if let lightmap = payload["lightmapSource"]?.stringValue, !lightmap.isEmpty {
                resolvedPayload["lightmapSource"] = .string(try lightmapPath(lightmap, relativeTo: sourceURL, resourceRootURL: resourceRootURL))
            }
            if let path = payload["rigGraph"]?.stringValue, !path.isEmpty {
                guard let url = resolveTileMapReference(path, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "rig3d") else {
                    throw AssetError.message("The rig graph must be a .rig3d resource inside project assets.")
                }
                resolvedPayload["rigGraph"] = .string(url.path)
            }
            if let path = payload["animationModifiers"]?.stringValue, !path.isEmpty {
                guard let url = resolveTileMapReference(path, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "animmod") else {
                    throw AssetError.message("Animation modifiers must be an .animmod resource inside project assets.")
                }
                resolvedPayload["animationModifiers"] = .string(url.path)
            }
            if let libraries = payload["animationLibraries"], libraries != .null {
                guard case let .array(values) = libraries else { throw AssetError.message("Animation libraries must be a list of .animlib references.") }
                resolvedPayload["animationLibraries"] = .array(try values.map { value in
                    guard case let .string(path) = value,
                        let url = resolveTileMapReference(path, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "animlib") else {
                        throw AssetError.message("Animation library must be an .animlib resource inside project assets.")
                    }
                    return .string(url.path)
                })
            }
            if case var .object(lod) = payload["lod"], case let .array(sources) = lod["sources"] {
                lod["sources"] = .array(try sources.map {
                    .string(try models.resolve($0.stringValue).path)
                })
                resolvedPayload["lod"] = .object(lod)
            }
        }
        if typeName == EditorBuiltInComponentType.tileMap,
            let reference = payload["map"]?.stringValue,
            !reference.isEmpty {
            guard let mapURL = resolveTileMapReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL) else {
                throw EditorTileMapReferenceError.invalid(reference)
            }
            let resource = try EditorTileMapResource.read(from: mapURL)
            resolvedPayload.merge(resource.componentPayload) { _, resource in resource }
            if let paths = resource.atlasTextures {
                resolvedPayload["atlasTextures"] = .array(try paths.map { path in
                    let url = URL(fileURLWithPath: path, relativeTo: mapURL.deletingLastPathComponent()).standardizedFileURL
                    guard EditorSessionSceneAssets.permits(url) else {
                        throw EditorTileMapReferenceError.invalid(path)
                    }
                    return .string(url.path)
                })
            }
            if let tileSetReference = resource.tileSetReference {
                let tileSetURL: URL
                if tileSetReference.hasPrefix("@res://"), let resourceRootURL {
                    tileSetURL = resourceRootURL.appendingPathComponent(String(tileSetReference.dropFirst("@res://".count))).standardizedFileURL
                } else {
                    tileSetURL = URL(fileURLWithPath: tileSetReference, relativeTo: mapURL.deletingLastPathComponent()).standardizedFileURL
                }
                let resolvedTileSetURL = tileSetURL.resolvingSymlinksInPath().standardizedFileURL
                guard EditorSessionSceneAssets.permits(resolvedTileSetURL) else {
                    throw EditorTileMapReferenceError.invalid(tileSetReference)
                }
                if tileSetReference.hasPrefix("@res://"), let resourceRootURL {
                    let rootPath = resourceRootURL.resolvingSymlinksInPath().standardizedFileURL.path
                    guard resolvedTileSetURL.path.hasPrefix(rootPath + "/") else {
                        throw EditorTileMapReferenceError.invalid(tileSetReference)
                    }
                }
                guard resolvedTileSetURL.pathExtension == "tileset", FileManager.default.fileExists(atPath: resolvedTileSetURL.path) else {
                    throw EditorTileMapReferenceError.invalid(tileSetReference)
                }
                resolvedPayload["tileSetReference"] = .string(resolvedTileSetURL.path)
            }
        }
        if typeName == EditorBuiltInComponentType.tileMap, EditorSessionSceneAssets.activeRoot != nil {
            if case let .array(atlases)? = resolvedPayload["atlasTextures"] {
                resolvedPayload["atlasTextures"] = .array(try atlases.map { atlas in
                    guard case let .string(path) = atlas, !path.isEmpty else {
                        throw EditorTileMapReferenceError.invalid("Tile atlas")
                    }
                    let url = URL(fileURLWithPath: path, relativeTo: sourceURL?.deletingLastPathComponent()).standardizedFileURL
                    guard EditorSessionSceneAssets.permits(url) else { throw EditorTileMapReferenceError.invalid(path) }
                    return .string(url.path)
                })
            }
            if let path = resolvedPayload["tileSetReference"]?.stringValue, !path.isEmpty {
                let url = URL(fileURLWithPath: path, relativeTo: sourceURL?.deletingLastPathComponent()).standardizedFileURL
                guard EditorSessionSceneAssets.permits(url) else { throw EditorTileMapReferenceError.invalid(path) }
                resolvedPayload["tileSetReference"] = .string(url.path)
            }
        }
        return resolvedPayload
    }

    @MainActor
    private static func registerEditorSceneComponents(loadsScriptableObjects: Bool) {
        EditorComponentRegistry.registerBuiltIns()
        EditorGizmo.registerComponent()
        if loadsScriptableObjects {
            ScriptableComponents.registerComponent()
        }
    }

    /// Installs a prepared preview without holding the UI actor for the whole scene.
    /// The caller suspends this world's hosted updates until installation finishes.
    @MainActor
    static func loadIncrementally(
        model: EditorSceneModel, into world: World, sourceURL: URL?, resourceRootURL: URL?, progressive: EditorSceneProgressiveLoad? = nil
    ) async throws -> EditorSceneRuntimeLoadResult {
        registerEditorSceneComponents(loadsScriptableObjects: false)
        let sourceURL = sourceURL?.resolvingSymlinksInPath().standardizedFileURL
        var assets = world.getResource(EditorSceneAssetCache.self) ?? EditorSceneAssetCache()
        assets.beginLoad()
        return try await ShaderGraphResourceScope.$rootPath.withValue(resourceRootURL?.path) {
            let state = Instantiation(
                model,
                world: world,
                loadsScriptableObjects: false,
                loadsPhysicsBodies: false,
                sourceURL: sourceURL,
                resourceRootURL: resourceRootURL,
                parentEntity: nil,
                idPrefix: "",
                ancestry: sourceURL.map { Set([$0]) } ?? [],
                assets: assets,
                progressive: progressive
            )
            defer {
                state.assets.finishLoad()
                world.insertResource(state.assets)
            }
            do {
                var batchStart = ContinuousClock.now
                for entity in model.entities {
                    try Task.checkCancellation()
                    state.instantiateEntity(entity)
                    if batchStart.duration(to: .now) >= .milliseconds(8) {
                        world.flush()
                        state.models = .init(sourceURL: sourceURL, resourceRootURL: resourceRootURL)
                        await Task.yield()
                        batchStart = .now
                    }
                }
                try Task.checkCancellation()
                state.models = .init(sourceURL: sourceURL, resourceRootURL: resourceRootURL)
                var links = EditorSceneParentLinks()
                for entity in model.entities {
                    try Task.checkCancellation()
                    state.link(entity, into: &links)
                    if batchStart.duration(to: .now) >= .milliseconds(8) {
                        await Task.yield()
                        batchStart = .now
                    }
                }
                for change in links.changes {
                    try Task.checkCancellation()
                    change.apply()
                    if batchStart.duration(to: .now) >= .milliseconds(8) {
                        world.flush()
                        await Task.yield()
                        batchStart = .now
                    }
                }
                try Task.checkCancellation()
                let result = state.finishHierarchy()
                let targets = result.csgTargets
                // The root map now includes nested placements under their editable owner.
                progressive?.attach = { placement, cache in
                    let entity = placement.entity
                    guard let owner = state.editorIDsByRuntimeEntityID[entity.id] else {
                        return
                    }
                    if let model = placement.model { entity.components[Model3DSource.self] = model }
                    if let spine = placement.spine { entity.components[SpineSource.self] = spine }
                    // Only this synchronous attachment borrows the worker's
                    // snapshot. Retaining it until the next import would force
                    // a full dictionary copy on every new resource.
                    state.assets = cache
                    defer { state.assets = EditorSceneAssetCache() }
                    state.assets.preparedOnly = true
                    let start = state.warnings.count
                    state.attachAssets(to: entity, name: placement.name, runtimeEditorID: owner)
                    if state.warnings.count > start {
                        state.warningsByEditorID[owner, default: []].append(contentsOf: state.warnings[start...])
                    }
                }
                progressive?.result = { state.snapshot(csgTargets: targets) }
                return result
            } catch {
                state.removeAll()
                throw error
            }
        }
    }

    @MainActor
    private static func instantiate(
        _ sceneModel: EditorSceneModel,
        in world: World,
        loadsScriptableObjects: Bool,
        loadsPhysicsBodies: Bool,
        sourceURL: URL?,
        resourceRootURL: URL?,
        parentEntity: Entity?,
        idPrefix: String,
        ancestry: Set<URL>,
        assets: inout EditorSceneAssetCache,
        progressive: EditorSceneProgressiveLoad? = nil
    ) -> EditorSceneRuntimeLoadResult {
        let state = Instantiation(
            sceneModel,
            world: world,
            loadsScriptableObjects: loadsScriptableObjects,
            loadsPhysicsBodies: loadsPhysicsBodies,
            sourceURL: sourceURL,
            resourceRootURL: resourceRootURL,
            parentEntity: parentEntity,
            idPrefix: idPrefix,
            ancestry: ancestry,
            assets: assets,
            progressive: progressive
        )
        defer { assets = state.assets }
        for entity in sceneModel.entities { state.instantiateEntity(entity) }
        return state.finish()
    }

    @MainActor
    private final class Instantiation {
        let sceneModel: EditorSceneModel
        let world: World
        let loadsScriptableObjects: Bool
        let loadsPhysicsBodies: Bool
        let sourceURL: URL?
        let resourceRootURL: URL?
        let parentEntity: Entity?
        let idPrefix: String
        let ancestry: Set<URL>
        let identityNamespace: String
        var assets: EditorSceneAssetCache
        var models: EditorModelResource.Batch
        weak var progressive: EditorSceneProgressiveLoad?
        var warnings: [String] = []
        var warningsByEditorID: [String: [String]] = [:]
        var assetPathsByEditorID: [String: Set<String>] = [:]
        var entityCount: Int
        var entitiesByEditorID: [String: Entity] = [:]
        var runtimeEntityIDsByEditorID: [String: Entity.ID] = [:]
        var editorIDsByRuntimeEntityID: [Entity.ID: String] = [:]

        init(
            _ sceneModel: EditorSceneModel,
            world: World,
            loadsScriptableObjects: Bool,
            loadsPhysicsBodies: Bool,
            sourceURL: URL?,
            resourceRootURL: URL?,
            parentEntity: Entity?,
            idPrefix: String,
            ancestry: Set<URL>,
            assets: EditorSceneAssetCache,
            progressive: EditorSceneProgressiveLoad? = nil,
            identityNamespace: String = UUID().uuidString
        ) {
            self.sceneModel = sceneModel
            self.world = world
            self.loadsScriptableObjects = loadsScriptableObjects
            self.loadsPhysicsBodies = loadsPhysicsBodies
            self.sourceURL = sourceURL
            self.resourceRootURL = resourceRootURL
            self.models = .init(sourceURL: sourceURL, resourceRootURL: resourceRootURL)
            self.parentEntity = parentEntity
            self.idPrefix = idPrefix
            self.ancestry = ancestry
            self.assets = assets
            self.progressive = progressive
            self.identityNamespace = identityNamespace
            self.entityCount = sceneModel.entities.count
            if world.getResource(UIComponentRuntimeResource.self) == nil {
                let runtime = UIComponentRuntime(resourceRoot: resourceRootURL ?? sourceURL?.deletingLastPathComponent() ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
                runtime.enableAdaScript(sourceRoot: EditorSceneViewportView.uiProjectRoot(from: runtime.resources.rootURL))
                world.insertResource(UIComponentRuntimeResource(runtime))
            }
            for script in EditorScriptComponentStore.shared.components {
                world.registerRuntimeComponent(script.runtime)
            }
        }

        func instantiateEntity(_ sceneEntity: EditorSceneEntity) {
            if loadsScriptableObjects, sceneEntity.components[EditorCSGScene.boxType] != nil {
                entityCount -= 1
                return
            }
            let entity = world.spawn(sceneEntity.name)
            entity.isActive = sceneEntity.enabled
            let runtimeEditorID = "\(idPrefix)\(sceneEntity.id)"
            let warningStart = warnings.count
            defer {
                if warnings.count > warningStart {
                    warningsByEditorID[runtimeEditorID, default: []].append(contentsOf: warnings[warningStart...])
                }
            }
            entity.components[AnimationSceneIdentity3D.self] = .init(namespace: identityNamespace, id: sceneEntity.id)
            entitiesByEditorID[sceneEntity.id] = entity
            runtimeEntityIDsByEditorID[runtimeEditorID] = entity.id
            editorIDsByRuntimeEntityID[entity.id] = runtimeEditorID

            for (componentName, componentPayload) in sceneEntity.components {
                if EditorCSGScene.isAuthoringComponent(componentName) { continue }
                if sceneEntity.components[EditorCSGScene.boxType] != nil, componentName != EditorBuiltInComponentType.transform { continue }
                if componentName == EditorBuiltInComponentType.scriptableComponents, !loadsScriptableObjects {
                    continue
                }
                if !loadsPhysicsBodies,
                   componentName == EditorBuiltInComponentType.physicsBody3D || componentName == EditorBuiltInComponentType.physicsBody2D {
                    // The editor renders authored transforms without simulation.
                    // Keep collider geometry in the document/Inspector rather than
                    // decoding a second copy into an unused preview physics body.
                    continue
                }
                guard
                    RuntimeTypeRegistry.componentType(named: componentName) != nil
                        || EditorComponentRegistry.descriptor(named: componentName) != nil
                else {
                    warnings.append("Unknown component: \(componentName)")
                    continue
                }

                do {
                    let resolvedPayload = try EditorSceneFileLoader.resolvedComponentPayload(
                        typeName: componentName, payload: componentPayload, models: &models
                    )
                    if EditorScriptComponentStore.shared.component(forKey: componentName) != nil {
                        warnings += AdaScriptSceneSchemaResolver.diagnose(
                            key: componentName,
                            fields: resolvedPayload.mapValues(\.jsonCompatibleValue),
                            schemas: EditorScriptComponentStore.shared.schemas,
                            reportsMissingFields: false
                        ).map { "\(sceneEntity.name): \($0.description)" }
                    }
                    if var component = try EditorComponentRegistry.decode(typeName: componentName, payload: resolvedPayload) {
                        do {
                            component = try EditorShaderFields.apply(component, payload: resolvedPayload, root: resourceRootURL, preview: !loadsPhysicsBodies)
                        } catch {
                            warnings.append("\(sceneEntity.name): \(L10n.text("Could not apply shader. Check the target and reimport.")) \(error.localizedDescription)")
                        }
                        if let ui = (component as? UIComponent) ?? (component as? CompanionPanel)?.ui {
                            let runtime = world.getResource(UIComponentRuntimeResource.self)?.runtime
                            if let source = ui.source {
                                try runtime?.validateScriptBindings(source: source)
                            }
                            // Script values arrive after ready/update. Keep the component until then,
                            // including when an input intentionally has no preview default.
                            if ui.behaviour != .worldSpace, ui.source?.scriptBindings.isEmpty != false {
                                _ = try ui.resolveView(runtime: runtime)
                            }
                        }
                        if !loadsPhysicsBodies, var terrain = component as? Terrain3DSource {
                            // Preview-only admission must never rewrite the scene's Play settings.
                            terrain.generatesCollision = false
                            terrain.queries = terrain.queries ?? .init()
                            EditorSceneFileLoader.insertComponent(terrain, into: entity, in: world)
                        } else {
                            EditorSceneFileLoader.insertComponent(component, into: entity, in: world)
                            // The built-in descriptor copies the canonical path validated above.
                            if let model = component as? Model3DSource, let root = models.rootPath,
                                componentName == EditorBuiltInComponentType.model3DSource,
                                model.source.hasPrefix(root + "/") {
                                entity.components[MeshTerrain3DSourceModelResource.self] = .init(
                                    resolvedPath: model.source, resourcePath: "@res://" + model.source.dropFirst(root.count + 1)
                                )
                            }
                        }
                    } else {
                        warnings.append("Component is not decodable: \(componentName)")
                    }
                } catch {
                    warnings.append("Failed to decode \(componentName): \(error.localizedDescription)")
                }
            }
            EditorSceneFileLoader.completeRuntimeBundle(for: entity, in: world)
            if !loadsScriptableObjects, !sceneEntity.enabled {
                // Render extractors traverse authored visibility through generated model nodes.
                world.insert(Visibility.hidden, for: entity.id)
            }
            #if !WASM
            if let progressive {
                progressive.deferAssets(on: entity, name: sceneEntity.name)
                return
            }
            #endif
            attachAssets(to: entity, name: sceneEntity.name, runtimeEditorID: runtimeEditorID)
        }

        func attachAssets(to entity: Entity, name: String, runtimeEditorID: String) {
            #if !WASM
            if let reference = entity.components[SpineSource.self], !reference.source.isEmpty {
                assetPathsByEditorID[runtimeEditorID, default: []].insert(reference.source)
                do {
                    let skeleton = try assets.skeleton(at: reference.source)
                    try reference.instantiate(skeleton, on: entity)
                } catch {
                    entity.components[SpineSourceState.self] = .init(reference: reference, error: error.localizedDescription)
                    warnings.append("Failed to load Spine on \(name): \(error.localizedDescription)")
                }
            }
            if let reference = entity.components[Model3DSource.self], !reference.source.isEmpty {
                assetPathsByEditorID[runtimeEditorID, default: []].formUnion(reference.previewDependencies)
                do {
                    let asset = try assets.model(at: reference.assetPath)
                    let alternatives = try (reference.lod?.sources ?? []).map { source in
                        try assets.model(at: source)
                    }
                    let libraries = try reference.animationLibraries.map { try assets.library(at: $0) }
                    let modifiers = try reference.animationModifiers.map { try assets.modifierStack(at: $0) }
                    let rig = try reference.rigGraph.map { try assets.rigGraph(at: $0) }
                    let lightmap = try reference.lightmapSource.isEmpty ? nil : assets.lightmap(at: reference.lightmapSource)
                    let root = try reference.instantiate(
                        asset,
                        alternatives: alternatives,
                        libraries: libraries,
                        modifiers: modifiers,
                        rigGraph: rig,
                        preloadedLightmap: lightmap,
                        in: world,
                        under: entity
                    )
                    func registerNodes(_ node: Entity) {
                        entityCount += 1
                        editorIDsByRuntimeEntityID[node.id] = runtimeEditorID
                        for child in node.children { registerNodes(child) }
                    }
                    registerNodes(root)
                    if let error = entity.components[Model3DSourceState.self]?.error {
                        warnings.append(L10n.text("Mesh collision on \(name): \(error)"))
                    }
                } catch {
                    entity.components[Model3DSourceState.self] = .init(reference: reference, error: error.localizedDescription)
                    warnings.append("Failed to load model on \(name): \(error.localizedDescription)")
                }
            }
            #endif
        }

        func removeAll() {
            for entity in entitiesByEditorID.values { world.removeEntity(entity.id, recursively: true) }
            world.flush()
        }

        func link(_ sceneEntity: EditorSceneEntity, into links: inout EditorSceneParentLinks) {
            guard let entity = entitiesByEditorID[sceneEntity.id] else {
                return
            }
            if let parentID = sceneEntity.parent, !parentID.isEmpty {
                guard let parent = entitiesByEditorID[parentID] else {
                    warn("Missing parent \(parentID) for entity \(sceneEntity.id)", id: idPrefix + sceneEntity.id)
                    return
                }
                guard parent !== entity else {
                    warn("Entity \(sceneEntity.id) cannot parent itself", id: idPrefix + sceneEntity.id)
                    return
                }
                links.connect(entity, to: parent)
            } else if let parentEntity {
                links.connect(entity, to: parentEntity)
            }
        }

        func finish() -> EditorSceneRuntimeLoadResult {
            var links = EditorSceneParentLinks()
            for entity in sceneModel.entities { link(entity, into: &links) }
            for change in links.changes { change.apply() }
            return finishHierarchy()
        }

        func finishHierarchy() -> EditorSceneRuntimeLoadResult {
            for (editorEntityID, clips) in Dictionary(grouping: sceneModel.animations ?? [], by: \.targetEntityID) {
                if loadsScriptableObjects, sceneModel.entities.contains(where: { $0.id == editorEntityID && $0.components[EditorCSGScene.boxType] != nil }) {
                    continue
                }
                guard let entity = entitiesByEditorID[editorEntityID] else {
                    warn("Missing animation target \(editorEntityID)", id: idPrefix + editorEntityID)
                    continue
                }
                guard let transform = world.get(Transform.self, from: entity.id) else {
                    warn("Animation target \(editorEntityID) has no Transform", id: idPrefix + editorEntityID)
                    continue
                }
                let runtimeClips = clips.map { $0.makeRuntimeClip(initialTransform: transform) }
                guard !runtimeClips.isEmpty else {
                    continue
                }
                world.insert(
                    KeyframeAnimator(clips: runtimeClips, initialClipName: runtimeClips.first?.name, isPlaying: true),
                    for: entity.id
                )
            }

            let nested = EditorSceneFileLoader.instantiateNestedScenes(
                in: sceneModel,
                entitiesByEditorID: entitiesByEditorID,
                world: world,
                loadsScriptableObjects: loadsScriptableObjects,
                loadsPhysicsBodies: loadsPhysicsBodies,
                sourceURL: sourceURL,
                resourceRootURL: resourceRootURL,
                idPrefix: idPrefix,
                ancestry: ancestry,
                assets: &assets,
                progressive: progressive
            )
            entityCount += nested.entityCount
            warnings.append(contentsOf: nested.warnings)
            warningsByEditorID.merge(nested.warningsByEditorID, uniquingKeysWith: +)
            assetPathsByEditorID.merge(nested.assetPathsByEditorID, uniquingKeysWith: { $0.union($1) })
            for (runtimeID, editorID) in nested.editorIDsByEntityID {
                editorIDsByRuntimeEntityID[runtimeID] = editorID
            }

            var csgTargets = nested.csgTargets
            for entity in sceneModel.entities where entity.components[EditorCSGScene.groupType] != nil {
                if let runtime = entitiesByEditorID[entity.id] {
                    let source = try? sceneModel.csgSource(entity, resourceRootURL: resourceRootURL)
                    csgTargets[idPrefix + entity.id] = .init(entityID: runtime.id, source: source)
                }
            }
            return snapshot(csgTargets: csgTargets)
        }

        func snapshot(csgTargets: [String: EditorCSGScene.PreviewTarget]) -> EditorSceneRuntimeLoadResult {
            return EditorSceneRuntimeLoadResult(
                entityCount: entityCount,
                warnings: warnings,
                entitiesByEditorID: runtimeEntityIDsByEditorID,
                editorIDsByEntityID: editorIDsByRuntimeEntityID,
                csgTargets: csgTargets,
                identityNamespace: identityNamespace,
                assetPathsByEditorID: assetPathsByEditorID,
                warningsByEditorID: warningsByEditorID
            )
        }

        private func warn(_ message: String, id: String) {
            warnings.append(message)
            warningsByEditorID[id, default: []].append(message)
        }
    }

    private static func insertComponent(_ component: any Component, into entity: Entity, in world: World) {
        world.insert(component, for: entity.id)
    }

    @MainActor
    private static func completeRuntimeBundle(for entity: Entity, in world: World) {
        SceneRuntimeBootstrap.prepareCamera(on: entity, in: world)
    }

    @MainActor
    private static func instantiateNestedScenes(
        in sceneModel: EditorSceneModel,
        entitiesByEditorID: [String: Entity],
        world: World,
        loadsScriptableObjects: Bool,
        loadsPhysicsBodies: Bool,
        sourceURL: URL?,
        resourceRootURL: URL?,
        idPrefix: String,
        ancestry: Set<URL>,
        assets: inout EditorSceneAssetCache,
        progressive: EditorSceneProgressiveLoad? = nil
    ) -> NestedSceneResult {
        var result = NestedSceneResult()
        for sceneEntity in sceneModel.entities {
            guard
                let instancePayload = sceneEntity.components[EditorBuiltInComponentType.sceneInstance],
                let reference = instancePayload["scene"]?.stringValue,
                !reference.isEmpty,
                let instanceEntity = entitiesByEditorID[sceneEntity.id]
            else {
                continue
            }
            let runtimeEditorID = "\(idPrefix)\(sceneEntity.id)"
            guard let nestedURL = resolveSceneReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL) else {
                result.warn("Unable to resolve nested scene \(reference)", id: runtimeEditorID)
                continue
            }
            guard !ancestry.contains(nestedURL) else {
                result.warn("Nested scene cycle: \(nestedURL.path)", id: runtimeEditorID)
                continue
            }
            do {
                if progressive != nil, assets.preparedScenes[nestedURL] == nil {
                    result.warn("Failed to load nested scene \(reference)", id: runtimeEditorID)
                    continue
                }
                let nestedModel = try assets.preparedScenes[nestedURL] ?? EditorSceneModel.decode(from: String(contentsOf: nestedURL, encoding: .utf8))
                var nestedAncestry = ancestry
                nestedAncestry.insert(nestedURL)
                let nested = instantiate(
                    nestedModel,
                    in: world,
                    loadsScriptableObjects: loadsScriptableObjects,
                    loadsPhysicsBodies: loadsPhysicsBodies,
                    sourceURL: nestedURL,
                    resourceRootURL: resourceRootURL,
                    parentEntity: instanceEntity,
                    idPrefix: "\(runtimeEditorID)/",
                    ancestry: nestedAncestry,
                    assets: &assets,
                    progressive: progressive
                )
                result.entityCount += nested.entityCount
                for warning in nested.warnings { result.warn("\(reference): \(warning)", id: runtimeEditorID) }
                result.assetPathsByEditorID[runtimeEditorID, default: []].formUnion(nested.assetPathsByEditorID.values.joined())
                result.csgTargets.merge(nested.csgTargets, uniquingKeysWith: { first, _ in first })
                for runtimeEntityID in nested.editorIDsByEntityID.keys {
                    result.editorIDsByEntityID[runtimeEntityID] = runtimeEditorID
                }
            } catch {
                result.warn("Failed to load nested scene \(reference): \(error.localizedDescription)", id: runtimeEditorID)
            }
        }
        return result
    }

    static func lightmapPath(_ reference: String, relativeTo sourceURL: URL?, resourceRootURL: URL?) throws -> String {
        if EditorSessionSceneAssets.activeRoot != nil, !reference.hasPrefix("@res://") {
            let url = URL(fileURLWithPath: reference, relativeTo: sourceURL?.deletingLastPathComponent()).standardizedFileURL
            guard EditorSessionSceneAssets.permits(url) else {
                throw AssetError.message("Lightmap must be inside the session assets.")
            }
            return url.path
        }
        guard reference.hasPrefix("@res://") else {
            return reference
        }
        guard let url = resolveTileMapReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "lightmaps") else {
            throw AssetError.message("Lightmap must be a .lightmaps resource inside project assets.")
        }
        return url.path
    }

    static func resolveTileMapReference(
        _ reference: String,
        relativeTo sourceURL: URL?,
        resourceRootURL: URL?,
        fileExtension: String = "tilemap"
    ) -> URL? {
        let root = resourceRootURL ?? sourceURL?.deletingLastPathComponent().deletingLastPathComponent()
        let url: URL
        if reference.hasPrefix("@res://") {
            guard let root else {
                return nil
            }
            url = root.appendingPathComponent(String(reference.dropFirst("@res://".count)))
        } else {
            guard let sourceURL else {
                return nil
            }
            url = sourceURL.deletingLastPathComponent().appendingPathComponent(reference)
        }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.pathExtension == fileExtension, EditorSessionSceneAssets.permits(resolved) else {
            return nil
        }
        if reference.hasPrefix("@res://") || ["particles", "animlib", "animmod", "rig3d"].contains(fileExtension), let root {
            let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved.path.hasPrefix(rootPath + "/") else {
                return nil
            }
        }
        return resolved
    }

    static func resolveSceneReference(
        _ reference: String,
        relativeTo sourceURL: URL?,
        resourceRootURL: URL?
    ) -> URL? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let resolvedURL: URL?
        if trimmed.hasPrefix("@res://") {
            guard let resourceRootURL else {
                return nil
            }
            resolvedURL = resourceRootURL.appendingPathComponent(String(trimmed.dropFirst("@res://".count)))
        } else if trimmed.hasPrefix("file://") {
            resolvedURL = URL(string: trimmed)
        } else if trimmed.hasPrefix("/") {
            resolvedURL = URL(fileURLWithPath: trimmed, isDirectory: false)
        } else {
            resolvedURL = sourceURL?.deletingLastPathComponent().appendingPathComponent(trimmed)
        }

        guard let resolvedURL else {
            return nil
        }
        let standardizedURL = resolvedURL.resolvingSymlinksInPath().standardizedFileURL
        guard EditorSessionSceneAssets.permits(standardizedURL) else {
            return nil
        }
        if trimmed.hasPrefix("@res://"), let resourceRootURL {
            let root = resourceRootURL.resolvingSymlinksInPath().standardizedFileURL.path
            guard standardizedURL.path == root || standardizedURL.path.hasPrefix("\(root)/") else {
                return nil
            }
        }
        return SceneDocumentFormat.isSceneFile(standardizedURL) ? standardizedURL : nil
    }
}

private struct NestedSceneResult {
    var entityCount = 0
    var warnings: [String] = []
    var editorIDsByEntityID: [Entity.ID: String] = [:]
    var csgTargets: [String: EditorCSGScene.PreviewTarget] = [:]
    var warningsByEditorID: [String: [String]] = [:]
    var assetPathsByEditorID: [String: Set<String>] = [:]

    mutating func warn(_ message: String, id: String) {
        warnings.append(message)
        warningsByEditorID[id, default: []].append(message)
    }
}

extension EditorSceneRuntimeLoadResult {
    static func emptyWithWarnings(_ warnings: [String]) -> EditorSceneRuntimeLoadResult {
        EditorSceneRuntimeLoadResult(entityCount: 0, warnings: warnings, entitiesByEditorID: [:], editorIDsByEntityID: [:])
    }
}
