import AdaEngine
import AdaSpine
import Foundation

/// Strong ownership belongs to the preview world, not the weak global handle index.
/// A reload retains only resources referenced by the replacement scene.
struct EditorSceneAssetCache: Resource {
    private(set) var models: [String: AssetHandle<ModelAsset3D>] = [:]
    private(set) var skeletons: [String: AssetHandle<SpineSkeleton>] = [:]
    private(set) var libraries: [String: AssetHandle<AnimationLibraryResource>] = [:]
    private(set) var modifiers: [String: AssetHandle<AnimationModifierResource>] = [:]
    private(set) var rigs: [String: AssetHandle<AnimationRigResource>] = [:]
    private(set) var lightmaps: [String: AssetHandle<LightmapSet3D>] = [:]
    private(set) var guideBounds: [String: AABB] = [:]
    var preparedOnly = false
    private var failures: [String: String] = [:]
    private var revisions: [String: FileRevision] = [:]
    private var usedModels: Set<String> = []
    private var usedSkeletons: Set<String> = []
    private var usedLibraries: Set<String> = []
    private var usedModifiers: Set<String> = []
    private var usedRigs: Set<String> = []
    private var usedLightmaps: Set<String> = []
    private(set) var preparedScenes: [URL: EditorSceneModel] = [:]

    mutating func beginLoad() {
        usedModels.removeAll(keepingCapacity: true)
        usedSkeletons.removeAll(keepingCapacity: true)
        usedLibraries.removeAll(keepingCapacity: true)
        usedModifiers.removeAll(keepingCapacity: true)
        usedRigs.removeAll(keepingCapacity: true)
        usedLightmaps.removeAll(keepingCapacity: true)
    }

    mutating func finishLoad() {
        retain(paths: usedModels.union(usedSkeletons).union(usedLibraries).union(usedModifiers).union(usedRigs).union(usedLightmaps))
    }

    mutating func retain(paths: Set<String>) {
        models = models.filter { paths.contains($0.key) }
        skeletons = skeletons.filter { paths.contains($0.key) }
        libraries = libraries.filter { paths.contains($0.key) }
        modifiers = modifiers.filter { paths.contains($0.key) }
        rigs = rigs.filter { paths.contains($0.key) }
        lightmaps = lightmaps.filter { paths.contains($0.key) }
        revisions = revisions.filter { paths.contains($0.key) }
        clearPreparation()
    }

    mutating func mergePrepared(_ prepared: Self) {
        models.merge(prepared.models, uniquingKeysWith: { _, next in next })
        skeletons.merge(prepared.skeletons, uniquingKeysWith: { _, next in next })
        libraries.merge(prepared.libraries, uniquingKeysWith: { _, next in next })
        modifiers.merge(prepared.modifiers, uniquingKeysWith: { _, next in next })
        rigs.merge(prepared.rigs, uniquingKeysWith: { _, next in next })
        lightmaps.merge(prepared.lightmaps, uniquingKeysWith: { _, next in next })
        revisions.merge(prepared.revisions, uniquingKeysWith: { _, next in next })
        failures = prepared.failures
        preparedScenes = prepared.preparedScenes
    }

    mutating func clearPreparation() {
        guideBounds.removeAll()
        failures.removeAll()
        preparedScenes.removeAll()
    }

    mutating func model(at path: String) throws -> ModelAsset3D {
        usedModels.insert(path)
        if let failure = failures[path] { throw AssetError.message(failure) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let handle = models[path], let asset = handle.asset {
            return asset
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Model has not loaded.")
        #else
            let handle =
                try models[path] == nil
                ? AssetsManager.loadSync(ModelAsset3D.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(ModelAsset3D.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let asset = handle.asset else { throw AssetError.message("Model has not loaded: \(path)") }
            models[path] = handle
            revisions[path] = revision
            return asset
        #endif
    }

    mutating func skeleton(at path: String) throws -> SpineSkeleton {
        usedSkeletons.insert(path)
        if let failure = failures[path] { throw AssetError.message(failure) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let handle = skeletons[path], let asset = handle.asset {
            return asset
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Spine skeleton has not loaded.")
        #else
            let handle =
                try skeletons[path] == nil
                ? AssetsManager.loadSync(SpineSkeleton.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(SpineSkeleton.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let asset = handle.asset else { throw AssetError.message("Spine skeleton has not loaded: \(path)") }
            skeletons[path] = handle
            revisions[path] = revision
            return asset
        #endif
    }

    mutating func library(at path: String) throws -> AnimationLibrary {
        usedLibraries.insert(path)
        if let failure = failures[path] { throw AssetError.message(failure) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let library = libraries[path]?.asset?.library {
            return library
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Animation library has not loaded.")
        #else
            let handle =
                try libraries[path] == nil
                ? AssetsManager.loadSync(AnimationLibraryResource.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(AnimationLibraryResource.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let library = handle.asset?.library else { throw AssetError.message("Animation library has not loaded: \(path)") }
            libraries[path] = handle
            revisions[path] = revision
            return library
        #endif
    }

    /// Decode/import off the UI actor, sequentially to bound temporary import memory.
    /// Invalid assets remain per-entity warnings instead of preventing the scene from opening.
    @concurrent
    static func prepare(
        model: EditorSceneModel,
        sourceURL: URL?,
        resourceRootURL: URL?,
        reusing previous: Self = Self(),
        refreshesResources: Bool = false,
        onReady: (@MainActor @Sendable (String?, Self) async throws -> Void)? = nil,
        onProgress: @Sendable (EditorSceneLoadingProgress) async -> Void = { _ in }
    ) async throws -> Self {
        var paths = Paths(reportsInvalidReferencesOnEntity: onReady != nil)
        try collect(model: model, sourceURL: sourceURL, resourceRootURL: resourceRootURL, ancestry: [], paths: &paths)
        var result = Self()
        result.preparedScenes = paths.scenes
        let total = paths.models.count + paths.skeletons.count + paths.libraries.count + paths.modifiers.count + paths.rigs.count + paths.lightmaps.count
        try Task.checkCancellation()
        let modelPaths = paths.models.sorted()
        if onReady != nil, !refreshesResources {
            // Supply only revision-matched bounds for the first preview.
            for path in modelPaths where previous.models[path] != nil && previous.revisions[path] == FileRevision(path: path) {
                result.models[path] = previous.models[path]
            }
        }
        if onReady != nil {
            let missing = modelPaths.filter { result.models[$0] == nil }
            result.guideBounds = try await readGuideBounds(missing)
        }
        try await onReady?(nil, result)
        result.guideBounds.removeAll()
        result.models.removeAll()
        var completed = 0
        await onProgress(EditorSceneLoadingProgress(phase: .resources, total: total))
        for path in modelPaths {
            try Task.checkCancellation()
            let name = URL(fileURLWithPath: String(path.prefix { $0 != "#" })).lastPathComponent
            await onProgress(EditorSceneLoadingProgress(phase: .resources, completed: completed, total: total, resourceName: name))
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.models[path], handle.asset != nil {
                    result.models[path] = handle
                } else if refreshesResources || previous.models[path] != nil {
                    result.models[path] = AssetHandle(try await AssetsManager.loadFresh(ModelAsset3D.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.models[path] = try await AssetsManager.load(ModelAsset3D.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch {
                result.failures[path] = error.localizedDescription
            }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(EditorSceneLoadingProgress(phase: .resources, completed: completed, total: total, resourceName: name))
        }
        for path in paths.skeletons.sorted() {
            try Task.checkCancellation()
            let name = URL(fileURLWithPath: path).lastPathComponent
            await onProgress(EditorSceneLoadingProgress(phase: .resources, completed: completed, total: total, resourceName: name))
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.skeletons[path], handle.asset != nil {
                    result.skeletons[path] = handle
                } else if refreshesResources || previous.skeletons[path] != nil {
                    result.skeletons[path] = AssetHandle(try await AssetsManager.loadFresh(SpineSkeleton.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.skeletons[path] = try await AssetsManager.load(SpineSkeleton.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch {
                result.failures[path] = error.localizedDescription
            }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(EditorSceneLoadingProgress(phase: .resources, completed: completed, total: total, resourceName: name))
        }
        for path in paths.libraries.sorted() {
            try Task.checkCancellation()
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.libraries[path], handle.asset != nil {
                    result.libraries[path] = handle
                } else if refreshesResources || previous.libraries[path] != nil {
                    result.libraries[path] = AssetHandle(try await AssetsManager.loadFresh(AnimationLibraryResource.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.libraries[path] = try await AssetsManager.load(AnimationLibraryResource.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch { result.failures[path] = error.localizedDescription }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(
                EditorSceneLoadingProgress(
                    phase: .resources,
                    completed: completed,
                    total: total,
                    resourceName: URL(fileURLWithPath: path).lastPathComponent
                )
            )
        }
        for path in paths.modifiers.sorted() {
            try Task.checkCancellation()
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.modifiers[path], handle.asset != nil {
                    result.modifiers[path] = handle
                } else if refreshesResources || previous.modifiers[path] != nil {
                    result.modifiers[path] = AssetHandle(try await AssetsManager.loadFresh(AnimationModifierResource.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.modifiers[path] = try await AssetsManager.load(AnimationModifierResource.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch { result.failures[path] = error.localizedDescription }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(
                EditorSceneLoadingProgress(
                    phase: .resources,
                    completed: completed,
                    total: total,
                    resourceName: URL(fileURLWithPath: path).lastPathComponent
                )
            )
        }
        for path in paths.rigs.sorted() {
            try Task.checkCancellation()
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.rigs[path], handle.asset != nil {
                    result.rigs[path] = handle
                } else if refreshesResources || previous.rigs[path] != nil {
                    result.rigs[path] = AssetHandle(try await AssetsManager.loadFresh(AnimationRigResource.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.rigs[path] = try await AssetsManager.load(AnimationRigResource.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch { result.failures[path] = error.localizedDescription }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(EditorSceneLoadingProgress(phase: .resources, completed: completed, total: total, resourceName: URL(fileURLWithPath: path).lastPathComponent))
        }
        for path in paths.lightmaps.sorted() {
            try Task.checkCancellation()
            do {
                let revision = FileRevision(path: path)
                if !refreshesResources, previous.revisions[path] == revision, let handle = previous.lightmaps[path], handle.asset != nil {
                    result.lightmaps[path] = handle
                } else if refreshesResources || previous.lightmaps[path] != nil {
                    result.lightmaps[path] = AssetHandle(try await AssetsManager.loadFresh(LightmapSet3D.self, at: EditorSessionSceneAssets.assetPath(path)))
                } else {
                    result.lightmaps[path] = try await AssetsManager.load(LightmapSet3D.self, at: EditorSessionSceneAssets.assetPath(path))
                }
                result.revisions[path] = revision
            } catch {
                result.failures[path] = error.localizedDescription
            }
            try Task.checkCancellation()
            try await onReady?(path, result)
            completed += 1
            await onProgress(
                EditorSceneLoadingProgress(
                    phase: .resources,
                    completed: completed,
                    total: total,
                    resourceName: URL(fileURLWithPath: path).lastPathComponent
                )
            )
        }
        try Task.checkCancellation()
        return result
    }

    /// Bounds use only the small JSON header. A fixed number of workers
    /// keeps temporary storage bounded and leaves full imports sequential.
    private static func readGuideBounds(_ paths: [String]) async throws -> [String: AABB] {
        guard !paths.isEmpty else {
            return [:]
        }
        let count = min(4, ProcessInfo.processInfo.activeProcessorCount, paths.count)
        return try await withThrowingTaskGroup(of: [String: AABB].self) { group in
            for lane in 0..<count {
                group.addTask {
                    var partial: [String: AABB] = [:]
                    for index in stride(from: lane, to: paths.count, by: count) {
                        try Task.checkCancellation()
                        let path = paths[index]
                        partial[path] = try? EditorModelGuideBounds.read(path)
                    }
                    return partial
                }
            }
            var result: [String: AABB] = [:]
            result.reserveCapacity(paths.count)
            for try await partial in group { result.merge(partial) { _, value in value } }
            try Task.checkCancellation()
            return result
        }
    }

    private struct Paths {
        let reportsInvalidReferencesOnEntity: Bool
        var models: Set<String> = []
        var skeletons: Set<String> = []
        var libraries: Set<String> = []
        var modifiers: Set<String> = []
        var rigs: Set<String> = []
        var lightmaps: Set<String> = []
        var scenes: [URL: EditorSceneModel] = [:]
    }

    private struct FileRevision: Equatable, Sendable {
        let modified: Date?
        let size: Int?

        init(path: String) {
            let file = String(path.prefix { $0 != "#" })
            let url = file.hasPrefix("file://") ? URL(string: file) : URL(fileURLWithPath: file)
            let values = try? url?.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            modified = values?.contentModificationDate
            size = values?.fileSize
        }
    }

    private static func collectAnimationPaths(
        _ entity: EditorSceneEntity, sourceURL: URL?, resourceRootURL: URL?, paths: inout Paths
    ) throws {
        if let path = entity.components[EditorBuiltInComponentType.model3DSource]?["rigGraph"]?.stringValue, !path.isEmpty {
            guard let url = EditorSceneFileLoader.resolveTileMapReference(path, relativeTo: sourceURL, resourceRootURL: resourceRootURL, fileExtension: "rig3d") else {
                throw AssetError.message("The rig graph must be a .rig3d resource inside project assets.")
            }
            paths.rigs.insert(url.path)
        }
        if let path = entity.components[EditorBuiltInComponentType.model3DSource]?["animationModifiers"]?.stringValue, !path.isEmpty {
            guard
                let url = EditorSceneFileLoader.resolveTileMapReference(
                    path,
                    relativeTo: sourceURL,
                    resourceRootURL: resourceRootURL,
                    fileExtension: "animmod"
                )
            else {
                throw AssetError.message("Animation modifiers must be an .animmod resource inside project assets.")
            }
            paths.modifiers.insert(url.path)
        }
        if let payload = entity.components[EditorBuiltInComponentType.model3DSource], let references = payload["animationLibraries"], references != .null {
            guard case let .array(values) = references else { throw AssetError.message("Animation libraries must be a list of resources.") }
            for value in values {
                guard case let .string(path) = value,
                    let url = EditorSceneFileLoader.resolveTileMapReference(
                        path,
                        relativeTo: sourceURL,
                        resourceRootURL: resourceRootURL,
                        fileExtension: "animlib"
                    )
                else {
                    throw AssetError.message("Animation library must be an .animlib resource inside project assets.")
                }
                paths.libraries.insert(url.path)
            }
        }
    }

    private static func collect(
        model: EditorSceneModel,
        sourceURL: URL?,
        resourceRootURL: URL?,
        ancestry: Set<URL>,
        paths: inout Paths
    ) throws {
        try Task.checkCancellation()
        var ancestry = ancestry
        if let sourceURL { ancestry.insert(sourceURL.resolvingSymlinksInPath().standardizedFileURL) }
        var models = EditorModelResource.Batch(sourceURL: sourceURL, resourceRootURL: resourceRootURL)
        for entity in model.entities {
            try Task.checkCancellation()
            do {
                try collectAnimationPaths(entity, sourceURL: sourceURL, resourceRootURL: resourceRootURL, paths: &paths)
            } catch {
                // The progressive loader validates the payload again on its owner,
                // where a bad reference becomes a local warning with an entity ID.
                if !paths.reportsInvalidReferencesOnEntity { throw error }
            }
            if let payload = entity.components[EditorBuiltInComponentType.model3DSource],
                let source = payload["source"]?.stringValue, !source.isEmpty,
                let url = try? models.resolve(source) {
                let voxel = payload["voxel"].flatMap { try? JSONDecoder().decode(VoxelImportSettings.self, from: JSONEncoder().encode($0)) }
                paths.models.insert(Model3DSource(source: url.path, voxel: voxel).assetPath)
                if let lightmap = payload["lightmapSource"]?.stringValue, !lightmap.isEmpty,
                    let path = try? EditorSceneFileLoader.lightmapPath(lightmap, relativeTo: sourceURL, resourceRootURL: resourceRootURL) {
                    paths.lightmaps.insert(path)
                }
                if case let .object(lod) = payload["lod"], case let .array(sources) = lod["sources"] {
                    for source in sources {
                        if let url = try? models.resolve(source.stringValue) {
                            paths.models.insert(url.path)
                        }
                    }
                }
            }
            if let source = entity.components[EditorBuiltInComponentType.spineSource]?["source"]?.stringValue, !source.isEmpty,
                let url = try? EditorSpineResource.resolve(source, sourceURL: sourceURL, resourceRootURL: resourceRootURL) {
                paths.skeletons.insert(url.path)
            }
            if let reference = entity.components[EditorBuiltInComponentType.sceneInstance]?["scene"]?.stringValue,
                let url = EditorSceneFileLoader.resolveSceneReference(reference, relativeTo: sourceURL, resourceRootURL: resourceRootURL),
                !ancestry.contains(url),
                let nested = paths.scenes[url] ?? (try? EditorSceneModel.decode(from: String(contentsOf: url, encoding: .utf8))) {
                paths.scenes[url] = nested
                try collect(model: nested, sourceURL: url, resourceRootURL: resourceRootURL, ancestry: ancestry, paths: &paths)
            }
        }
    }
}

extension EditorSceneAssetCache {
    mutating func lightmap(at path: String) throws -> LightmapSet3D {
        usedLightmaps.insert(path)
        if let failure = failures[path] { throw AssetError.message(failure) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let asset = lightmaps[path]?.asset {
            return asset
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Lightmap has not loaded.")
        #else
            let handle =
                try lightmaps[path] == nil
                ? AssetsManager.loadSync(LightmapSet3D.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(LightmapSet3D.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let asset = handle.asset else { throw AssetError.message("Lightmap has not loaded: \(path)") }
            lightmaps[path] = handle
            revisions[path] = revision
            return asset
        #endif
    }

    mutating func rigGraph(at path: String) throws -> AnimationRigGraph {
        usedRigs.insert(path)
        if let error = failures[path] { throw AssetError.message(error) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let graph = rigs[path]?.asset?.graph {
            return graph
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Rig graph has not loaded: \(path)")
        #else
            let handle =
                try rigs[path] == nil
                ? AssetsManager.loadSync(AnimationRigResource.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(AnimationRigResource.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let graph = handle.asset?.graph else { throw AssetError.message("Rig graph has not loaded: \(path)") }
            rigs[path] = handle
            revisions[path] = revision
            return graph
        #endif
    }

    mutating func modifierStack(at path: String) throws -> AnimationModifierStack {
        usedModifiers.insert(path)
        if let failure = failures[path] { throw AssetError.message(failure) }
        if preparedOnly || revisions[path] == FileRevision(path: path), let stack = modifiers[path]?.asset?.stack {
            return stack
        }
        guard !preparedOnly else { throw AssetError.message("Resource unavailable: \(path)") }
        let revision = FileRevision(path: path)
        #if WASM
            throw AssetError.message("Animation modifiers have not loaded.")
        #else
            let handle =
                try modifiers[path] == nil
                ? AssetsManager.loadSync(AnimationModifierResource.self, at: EditorSessionSceneAssets.assetPath(path))
                : AssetHandle(AssetsManager.loadFreshSync(AnimationModifierResource.self, at: EditorSessionSceneAssets.assetPath(path)))
            guard let stack = handle.asset?.stack else { throw AssetError.message("Animation modifiers have not loaded: \(path)") }
            modifiers[path] = handle
            revisions[path] = revision
            return stack
        #endif
    }
}
