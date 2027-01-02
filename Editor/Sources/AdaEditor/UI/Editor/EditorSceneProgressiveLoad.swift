@_spi(Internal) import AdaApp
@_spi(AdaEngine) import AdaEngine
import AdaSpine
import Foundation

extension Model3DSource {
    var previewDependencies: Set<String> {
        var paths: Set<String> = [assetPath]
        paths.formUnion(lod?.sources ?? [])
        paths.formUnion(animationLibraries)
        if let animationModifiers { paths.insert(animationModifiers) }
        if let rigGraph { paths.insert(rigGraph) }
        if !lightmapSource.isEmpty { paths.insert(lightmapSource) }
        return paths
    }
}

/// One generation owns the pending placements. No temporary entity or guide is
/// written to the document, and no source system can race an unfinished import.
@MainActor
final class EditorSceneProgressiveLoad {
    struct Placement {
        let entity: Entity
        let name: String
        let model: Model3DSource?
        let spine: SpineSource?
        var missing: Int
    }

    struct Guide {
        let matrix: Transform3D
        var bounds: AABB?
    }

    private var waiting: [String: [Entity.ID]] = [:]
    private var placements: [Entity.ID: Placement] = [:]
    private(set) var guides: [Entity.ID: Guide] = [:]
    var attach: ((Placement, EditorSceneAssetCache) -> Void)?
    var result: (() -> EditorSceneRuntimeLoadResult)?

    func deferAssets(on entity: Entity, name: String) {
        let model = entity.components[Model3DSource.self].flatMap { $0.source.isEmpty ? nil : $0 }
        let spine = entity.components[SpineSource.self].flatMap { $0.source.isEmpty ? nil : $0 }
        guard model != nil || spine != nil else {
            return
        }
        var paths = model?.previewDependencies ?? []
        if model != nil { entity.components[Model3DSource.self] = nil }
        if let spine {
            paths.insert(spine.source)
            entity.components[SpineSource.self] = nil
        }
        placements[entity.id] = Placement(entity: entity, name: name, model: model, spine: spine, missing: paths.count)
        for path in paths { waiting[path, default: []].append(entity.id) }
    }

    /// One pass over the shared ancestors of pending placements. Resolve the
    /// chain iteratively so a deeply nested model does not use the call stack.
    private struct GuideTransforms {
        private enum State {
            case blocked
            case visible(Transform3D)
        }

        private var resolved: [Entity.ID: State] = [:]
        private var path: [Entity] = []

        mutating func matrix(for entity: Entity) -> Transform3D? {
            path.removeAll(keepingCapacity: true)
            var current: Entity? = entity
            var matrix = Transform3D.identity
            while let node = current {
                if let state = resolved[node.id] {
                    guard case let .visible(parent) = state else {
                        return nil
                    }
                    matrix = parent
                    break
                }
                // During the walk a second visit means a cycle. Hidden or
                // inactive ancestors leave the whole pending path blocked.
                resolved[node.id] = .blocked
                guard node.isActive, node.components[Visibility.self] != .hidden else {
                    return nil
                }
                path.append(node)
                current = node.parent
            }
            for node in path.reversed() {
                if let transform = node.components[Transform.self] {
                    matrix = matrix * transform.matrix
                }
                resolved[node.id] = .visible(matrix)
            }
            return matrix
        }
    }

    func makeGuides(using cache: EditorSceneAssetCache) {
        var cached = cache.guideBounds
        var transforms = GuideTransforms()
        guides.removeAll(keepingCapacity: true)
        guides.reserveCapacity(placements.count)
        for (id, placement) in placements {
            guard let matrix = transforms.matrix(for: placement.entity) else { continue }
            var bounds: AABB?
            if case let .aabb(box)? = placement.entity.components[BoundingComponent.self]?.bounds, !box.isEmpty {
                bounds = box
            } else if let path = placement.model?.assetPath {
                if cached[path] == nil, let asset = cache.models[path]?.asset {
                    cached[path] = EditorModelAssetPreviewModel.bounds(of: asset)
                }
                bounds = cached[path]
            }
            guides[id] = Guide(matrix: matrix, bounds: bounds)
        }
    }

    func ready(for path: String?, cache: EditorSceneAssetCache) -> (owners: [Entity.ID], guidesChanged: Bool) {
        // At end of discovery, unmatched paths must become diagnostics, never synchronous imports.
        guard let path else {
            return (Array(placements.keys), false)
        }
        let ids = waiting.removeValue(forKey: path) ?? []
        var ready: [Entity.ID] = []
        var guidesChanged = false
        var bounds: AABB?
        for id in ids {
            guard var placement = placements[id] else { continue }
            placement.missing -= 1
            if placement.missing == 0 {
                ready.append(id)
            } else {
                placements[id] = placement
                if placement.model?.assetPath == path, let asset = cache.models[path]?.asset {
                    if bounds == nil { bounds = EditorModelAssetPreviewModel.bounds(of: asset) }
                    if let guide = guides[id], guide.bounds != bounds {
                        guides[id]?.bounds = bounds
                        guidesChanged = true
                    }
                }
            }
        }
        return (ready, guidesChanged)
    }

    func install(_ id: Entity.ID, cache: EditorSceneAssetCache) {
        guard let placement = placements.removeValue(forKey: id) else {
            return
        }
        guides[id] = nil
        attach?(placement, cache)
    }
}

extension EditorSceneViewportModel {
    func changePreview(_ update: @MainActor () async throws -> Void) async throws {
        try Task.checkCancellation()
        if let sceneApplication {
            try await sceneApplication.withHostedUpdatesSuspended(update)
        } else {
            try await update()
        }
    }

    func attachReadyAssets(_ load: EditorSceneProgressiveLoad, path: String?, cache: EditorSceneAssetCache, world: World) async throws {
        try Task.checkCancellation()
        let (ready, guidesChanged) = load.ready(for: path, cache: cache)
        // Another LOD arriving changes progress but may leave every guide
        // and placement intact. The progress strip observes its own state.
        if ready.isEmpty && guidesChanged {
            invalidatePreviewFrame()
            onPreviewBatch?()
        }
        var index = 0
        while index < ready.count {
            try await changePreview {
                let start = ContinuousClock.now
                ShaderGraphResourceScope.$rootPath.withValue(self.sceneResourceRootURL?.path) {
                    EditorShaderPreview.$active.withValue(self.shaderPreview) {
                        repeat {
                            load.install(ready[index], cache: cache)
                            index += 1
                        } while index < ready.count && start.duration(to: .now) < .milliseconds(6)
                    }
                }
                world.flush()
                self.invalidatePreviewFrame()
                self.onPreviewBatch?()
            }
            // Further batches must yield outside exclusive world access.
            // After the last one, prepare already returns to the import worker.
            if index < ready.count { await Task.yield() }
            try Task.checkCancellation()
        }
    }

    func installSceneRuntimeIncrementally(_ model: EditorSceneModel, in world: World, progressive: EditorSceneProgressiveLoad) async throws {
        let previousEntityIDs = takeRuntimeOwners()
        var batchStart = ContinuousClock.now
        // A single owner can contain the whole scene. Check the budget
        // inside that subtree and preserve the world's depth-first order.
        var pending: [Entity.ID] = []
        for id in previousEntityIDs where id != cameraEntityID {
            pending.append(id)
            while let next = pending.popLast() {
                guard let entity = world.getEntityByID(next) else { continue }
                if let relation = entity.components[RelationshipComponent.self] {
                    pending.append(contentsOf: relation.children.reversed())
                }
                world.removeEntity(entity)
                if batchStart.duration(to: .now) >= .milliseconds(8) {
                    world.flush()
                    await Task.yield()
                    batchStart = .now
                }
            }
        }
        world.flush()
        try Task.checkCancellation()
        let result = try await EditorSessionSceneAssets.$activeRoot.withValue(world.getResource(EditorSessionSceneAssets.self)?.root) {
            try await EditorShaderPreview.$active.withValue(shaderPreview) {
                try await EditorSceneFileLoader.loadIncrementally(
                    model: model, into: world, sourceURL: sceneSourceURL, resourceRootURL: sceneResourceRootURL, progressive: progressive
                )
            }
        }
        if Task.isCancelled {
            for id in result.entitiesByEditorID.values {
                world.removeEntity(id, recursively: true)
                if batchStart.duration(to: .now) >= .milliseconds(8) {
                    world.flush()
                    await Task.yield()
                    batchStart = .now
                }
            }
            world.flush()
            throw CancellationError()
        }
        world.flush()
        publishRuntimeMappings(result, in: world)
    }

    func drawPendingGuides(in context: inout UIGraphicsContext, projection: Transform3D, size: Size, theme: Theme) {
        guard let progressiveLoad else {
            return
        }
        let color = theme.editorColors.blue.opacity(0.7)
        for guide in progressiveLoad.guides.values {
            if let bounds = guide.bounds, !bounds.isEmpty {
                drawMeshBounds(bounds, matrix: guide.matrix, in: &context, projection: projection, size: size, color: color)
            } else if let point = project(guide.matrix.origin, viewProjection: projection, size: size),
                      point.x >= 0, point.x <= size.width, point.y >= 0, point.y <= size.height {
                // Project the local basis to communicate orientation and scale
                // without claiming the asset fills a particular box.
                for axis in 0..<3 {
                    var offset = Vector3.zero
                    offset[axis] = 0.25
                    let end = (guide.matrix * Vector4(offset, 1)).xyz
                    guard let target = project(end, viewProjection: projection, size: size) else { continue }
                    let delta = target - point
                    let length = delta.squaredLength.squareRoot()
                    guard length.isFinite, length > 0.01 else { continue }
                    let arm = delta * (min(16, max(3, length)) / length)
                    context.drawLine(start: point - arm, end: point + arm, lineWidth: 1.5, color: color)
                }
            }
        }
    }
}

/// Read only bounded glTF JSON metadata off the UI actor. Never follow buffer
/// references or guess the size of skinned, morphed or instanced geometry.
struct EditorModelGuideBounds: Decodable {
    struct Scene: Decodable { let nodes: [Int] }
    struct Mesh: Decodable {
        struct Primitive: Decodable {
            let attributes: [String: Int]
            let targets: [[String: Int]]?
        }
        let primitives: [Primitive]
    }
    struct Accessor: Decodable {
        let min: [Float]?
        let max: [Float]?
    }
    struct Node: Decodable {
        let mesh: Int?
        let children: [Int]?
        let matrix, translation, scale, rotation: [Float]?
        let skin: Int?
        let extensions: [String: Ignored]?
        struct Ignored: Decodable {}

        var local: Transform3D? {
            if let matrix {
                guard matrix.count == 16 else {
                    return nil
                }
                func column(_ i: Int) -> Vector4 { Vector4(matrix[i], matrix[i + 1], matrix[i + 2], matrix[i + 3]) }
                return Transform3D(column(0), column(4), column(8), column(12))
            }
            let t = translation ?? [0, 0, 0]
            let s = scale ?? [1, 1, 1]
            let r = rotation ?? [0, 0, 0, 1]
            guard t.count == 3, s.count == 3, r.count == 4 else {
                return nil
            }
            return GLTFImportResult.NodeTRS(
                translation: Vector3(t[0], t[1], t[2]),
                rotation: Quat(x: r[0], y: r[1], z: r[2], w: r[3]),
                scale: Vector3(s[0], s[1], s[2])
            ).matrix
        }
    }

    let scene: Int?
    let scenes: [Scene]
    let nodes: [Node]
    let meshes: [Mesh]
    let accessors: [Accessor]

    static func read(_ path: String) throws -> AABB? {
        let url = URL(fileURLWithPath: path)
        let binary = url.pathExtension.lowercased() == "glb"
        guard binary || url.pathExtension.lowercased() == "gltf",
              EditorSessionSceneAssets.permits(url) else { return nil }
        #if WASM
        return nil
        #else
        let limit = 256 * 1024
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var count = limit + 1
        if binary {
            guard let header = try file.read(upToCount: 20), header.count == 20,
                  header.prefix(4) == Data("glTF".utf8), header.suffix(4) == Data("JSON".utf8) else { return nil }
            count = header[12..<16].reversed().reduce(0) { ($0 << 8) | Int($1) }
            guard count > 0, count <= limit else {
                return nil
            }
        }
        guard let json = try file.read(upToCount: count), json.count <= limit else {
            return nil
        }
        return try JSONDecoder().decode(Self.self, from: json).bounds()
        #endif
    }

    private func bounds() -> AABB? {
        guard scenes.indices.contains(scene ?? 0) else {
            return nil
        }
        var pending = scenes[scene ?? 0].nodes.map { ($0, Transform3D.identity) }
        var visited: Set<Int> = []
        var lower = Vector3(Float.greatestFiniteMagnitude)
        var upper = -lower
        var budget = 8192
        while let (id, parent) = pending.popLast() {
            guard nodes.indices.contains(id), visited.insert(id).inserted, let local = nodes[id].local,
                  nodes[id].skin == nil, nodes[id].extensions?["EXT_mesh_gpu_instancing"] == nil else { return nil }
            let transform = parent * local
            for child in nodes[id].children ?? [] { pending.append((child, transform)) }
            guard let mesh = nodes[id].mesh else { continue }
            guard meshes.indices.contains(mesh) else {
                return nil
            }
            for primitive in meshes[mesh].primitives {
                budget -= 1
                guard budget >= 0, primitive.targets == nil,
                      let index = primitive.attributes["POSITION"], accessors.indices.contains(index),
                      let low = accessors[index].min, let high = accessors[index].max,
                      low.count == 3, high.count == 3, (0..<3).allSatisfy({ low[$0] <= high[$0] }) else { return nil }
                for x in [low[0], high[0]] {
                    for y in [low[1], high[1]] {
                        for z in [low[2], high[2]] {
                            let point = (transform * Vector4(x, y, z, 1)).xyz
                            for axis in 0..<3 {
                                guard point[axis].isFinite else {
                                    return nil
                                }
                                lower[axis] = min(lower[axis], point[axis])
                                upper[axis] = max(upper[axis], point[axis])
                            }
                        }
                    }
                }
            }
        }
        guard lower.x <= upper.x else {
            return nil
        }
        return AABB(min: lower, max: upper)
    }
}
