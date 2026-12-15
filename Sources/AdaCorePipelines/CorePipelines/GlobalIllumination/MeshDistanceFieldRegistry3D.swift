import AdaAssets
import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
#if canImport(Dispatch) && !os(WASI)
import Dispatch
#endif
import Foundation
import Math
import Synchronization

/// One mesh part of one placement that may block light or light its neighbours.
struct OccluderPlacement3D {
    struct ID: Hashable, Sendable {
        let entity: Entity.ID
        let part: UInt64
        /// The static placement inside an instanced mesh; nil for an ordinary mesh entity.
        let instance: UInt64?
    }

    let id: ID
    let part: Mesh.Part
    let transform: Transform3D
    /// The colour and emission the surface cache takes from the material of the part.
    var surface = SurfaceMaterial3D()
    /// False keeps the placement out of the surface cache while it still blocks light.
    var contributesLight = true
    /// False lets light through the placement while it still lights its neighbours.
    var occludes = true

    /// How far beyond the radius a placement that was collected before stays, so that one near the edge does not
    /// enter and leave the field from frame to frame.
    static func keepMargin(radius: Float) -> Float {
        radius * 0.1
    }

    /// Opaque and alpha-tested static triangle parts of geometry that blocks light, lights its neighbours or both,
    /// before any camera culling or level of detail selection.
    ///
    /// With `cameras`, only placements whose bounds lie within `radius` of one of them are collected, so that
    /// scenery far from every view costs neither memory nor field builds. Placements in `kept` stay until they are
    /// ``keepMargin(radius:)`` beyond it. `materials` keeps the surface materials between frames.
    static func collect(
        from sources: [Mesh3DRenderSource],
        around cameras: [Vector3]? = nil,
        radius: Float = .infinity,
        keeping kept: Set<ID> = [],
        materials: SurfaceMaterialCache3D? = nil
    ) -> [Self] {
        var placements: [Self] = []
        var keptEntities: Set<Entity.ID>?
        let outer = radius + keepMargin(radius: radius)
        let candidates = candidateIndices(in: sources, cameras: cameras, outer: outer)
        for offset in 0..<(candidates?.count ?? sources.count) {
            let index = candidates?[offset] ?? offset
            if let cameras, let bounds = sources[index].bounds {
                if candidates == nil && !isNear(bounds, cameras: cameras, radius: outer) { continue }
                if !isNear(bounds, cameras: cameras, radius: radius) {
                    // Only sources in the hysteresis band require an entity lookup.
                    if keptEntities == nil { keptEntities = Set(kept.map(\.entity)) }
                    guard keptEntities?.contains(sources[index].entity) == true else { continue }
                }
            }
            let source = sources[index]
            guard source.occludes || source.contributesLight, source.skinningBuffer == nil, source.morphBuffers.isEmpty, !source.mesh.hasMorphTargets else {
                continue
            }
            for (modelIndex, model) in source.mesh.models.enumerated() {
                for (partIndex, part) in model.parts.enumerated() where occludes(part, of: source) {
                    let key = Mesh3DRenderSource.morphKey(model: modelIndex, part: partIndex)
                    let material = source.materials[part.materialIndex]
                    let surface = materials?.surface(for: material) ?? SurfaceMaterial3D(material)
                    if let instances = source.instances {
                        for instance in instances {
                            let transform = source.transform * instance.transform
                            let id = ID(entity: source.entity, part: key, instance: instance.id)
                            if let cameras {
                                let bounds = MeshVisibility3DMath.transformed(source.mesh.bounds, by: transform)
                                if !isNear(bounds, cameras: cameras, radius: outer) || !isNear(bounds, cameras: cameras, radius: radius) && !kept.contains(id) {
                                    continue
                                }
                            }
                            placements.append(Self(
                                id: id,
                                part: part,
                                transform: transform,
                                surface: surface,
                                contributesLight: source.contributesLight,
                                occludes: source.occludes
                            ))
                        }
                    } else {
                        let id = ID(entity: source.entity, part: key, instance: nil)
                        placements.append(Self(
                            id: id,
                            part: part,
                            transform: source.transform,
                            surface: surface,
                            contributesLight: source.contributesLight,
                            occludes: source.occludes
                        ))
                    }
                }
            }
        }
        return placements
    }

    /// Scan large source arrays in contiguous ranges. Only bounds are read in parallel.
    /// Joining in source order keeps mesh and material resolution deterministic on the caller.
    /// Small scenes use the original in-place loop with no temporary index array.
    private static func candidateIndices(
        in sources: [Mesh3DRenderSource], cameras: [Vector3]?, outer: Float
    ) -> [Int]? {
        #if canImport(Dispatch) && !os(WASI)
        let partitions = min(8, sources.count / 8192)
        guard partitions > 1, let cameras, outer.isFinite else {
            return nil
        }
        let ranges = Mutex(Array(repeating: [Int](), count: partitions))
        DispatchQueue.concurrentPerform(iterations: partitions) { part in
            var selected: [Int] = []
            let start = sources.count * part / partitions
            let end = sources.count * (part + 1) / partitions
            for index in start..<end {
                if let bounds = sources[index].bounds, !isNear(bounds, cameras: cameras, radius: outer) {
                    continue
                }
                selected.append(index)
            }
            ranges.withLock { $0[part] = selected }
        }
        return ranges.withLock { $0.flatMap { $0 } }
        #else
        return nil
        #endif
    }

    /// Whether the box lies within `radius` of any of the cameras.
    private static func isNear(_ bounds: AABB, cameras: [Vector3], radius: Float) -> Bool {
        cameras.contains { camera in
            (camera - min(max(camera, bounds.min), bounds.max)).squaredLength <= radius * radius
        }
    }

    private static func occludes(_ part: Mesh.Part, of source: Mesh3DRenderSource) -> Bool {
        guard part.primitiveTopology == .triangleList, min(part.indexCount, part.meshDescriptor.indicies.count) >= 3,
            source.materials.indices.contains(part.materialIndex)
        else {
            return false
        }
        let material = source.materials[part.materialIndex]
        guard !PathTracing3DScene.isRasterOverlay(material, castsShadows: source.castShadows) else {
            return false
        }
        // The main pass draws every other material as opaque.
        guard let pbr = material as? PBRMaterial else {
            return true
        }
        return !(pbr is AtmosphereMaterial) && pbr.effectiveAlphaMode != .blend && pbr.terrainBindings == nil
    }
}

/// Where one mesh field lives in the shared mesh data.
struct MeshDistanceFieldSlot3D: Equatable, Sendable {
    let key: MeshDistanceFieldKey
    /// The first sample of the field inside the shared data. It moves when fields are added or released.
    let dataOffset: Int
    let resolution: SIMD3<Int>
    let minimum: Vector3
    let voxelSize: Float
    let range: Float
}

/// Where the surface data of one geometry and material lives in the shared surface data.
struct MeshSurfaceSlot3D: Equatable, Sendable {
    let key: MeshSurfaceDataKey
    /// The first word of the data. Colour words come first, then as many emission words.
    let dataOffset: Int
    let resolution: SIMD3<Int>
    let minimum: Vector3
    let voxelSize: Float
}

/// A placement whose mesh field is ready.
struct SceneDistanceFieldInstance3D: Equatable, Sendable {
    let id: OccluderPlacement3D.ID
    let transform: Transform3D
    let bounds: AABB
    let field: MeshDistanceFieldSlot3D
    /// Nil while the surface data is built, or when it did not fit the budget.
    var surface: MeshSurfaceSlot3D?
    var contributesLight = true
    /// False keeps the placement out of the occluding channel of the scene field.
    var occludes = true

    init(
        id: OccluderPlacement3D.ID,
        transform: Transform3D,
        bounds: AABB,
        field: MeshDistanceFieldSlot3D,
        surface: MeshSurfaceSlot3D? = nil,
        contributesLight: Bool = true,
        occludes: Bool = true
    ) {
        self.id = id
        self.transform = transform
        self.bounds = bounds
        self.field = field
        self.surface = surface
        self.contributesLight = contributesLight
        self.occludes = occludes
    }
}

/// Builds mesh fields in the background and shares them between placements.
final class MeshDistanceFieldRegistry3D: Resource, Sendable {
    typealias Job = @Sendable () -> Void
    typealias Scheduler = @Sendable (@escaping Job) -> Void

    struct Resolution: Sendable {
        var instances: [SceneDistanceFieldInstance3D] = []
        /// Distinct fields in use.
        var representedMeshes = 0
        var pendingMeshes = 0
        var excludedMeshes = 0
        /// Meshes that block light without surface data, because it failed or exceeded its budget.
        var surfacelessMeshes = 0
        /// Bytes of the shared mesh data.
        var memoryBytes = 0
        /// The samples of every loaded field, addressed by ``MeshDistanceFieldSlot3D/dataOffset``.
        var meshData: [Int16] = []
        /// Changes whenever ``meshData`` changes.
        var meshDataRevision = 0
        /// Colour and emission words of every loaded surface, addressed by ``MeshSurfaceSlot3D/dataOffset``.
        var surfaceData: [UInt32] = []
        var surfaceDataRevision = 0
        var surfaceMemoryBytes = 0
        /// Change only when the data is packed again; between them, new data is only appended.
        var meshDataLayout = 0
        var surfaceDataLayout = 0
        /// The placements, the builds and the data are the same as in the previous call.
        var reused = false
    }

    static let defaultMaximumBytes = 64 * 1024 * 1024

    /// Built fields are kept between runs in the caches directory of the user, when there is one.
    static var defaultCacheDirectory: URL? {
        (try? FileSystem.current.url(for: .cachesDirectory))?.appendingPathComponent("AdaEngine/MeshDistanceFields")
    }
    static let defaultMaximumConcurrentBuilds = 2

    /// A field build is long synchronous work, so it is detached from the render actor and its priority.
    static let background: Scheduler = { job in
        _ = Task.detached(priority: .utility) { job() }
    }

    /// The buffers identify a geometry. The owning ``Source`` keeps them alive, so an identifier is not reused.
    private struct Geometry: Hashable, Sendable {
        let vertices: ObjectIdentifier
        let indices: ObjectIdentifier
        let indexCount: Int
        /// The colours that were baked, so that a material change builds again.
        let surface: UInt64

        init(_ part: Mesh.Part, surface: UInt64) {
            vertices = ObjectIdentifier(part.vertexBuffer)
            indices = ObjectIdentifier(part.indexBuffer)
            indexCount = part.indexCount
            self.surface = surface
        }
    }

    private struct Built: Sendable {
        let field: MeshDistanceField
        /// The bounds of the indexed vertices, without the padding of the sampled grid.
        let bounds: AABB
        let surface: MeshSurfaceData?
    }

    private struct Completion: Sendable {
        let geometry: Geometry
        let part: Mesh.Part
        let result: Result<Built, MeshDistanceFieldError>
    }

    /// What build jobs share with the registry.
    private final class Inbox: Sendable {
        let completions = Mutex<[Completion]>([])
        let fields = Mutex<[MeshDistanceFieldKey: MeshDistanceField]>([:])
    }

    private enum Status: Sendable {
        case queued
        case building
        case ready(MeshDistanceFieldKey, bounds: AABB, surface: MeshSurfaceDataKey?)
        case overBudget(bytes: Int)
        case failed
    }

    private struct Source: Sendable {
        let part: Mesh.Part
        let material: SurfaceMaterial3D
        var status: Status
    }

    private struct State: Sendable {
        var sources: [Geometry: Source] = [:]
        var fields: [MeshDistanceFieldKey: MeshDistanceField] = [:]
        var memoryBytes = 0
        var runningBuilds = 0
        var slots: [MeshDistanceFieldKey: MeshDistanceFieldSlot3D] = [:]
        var meshData: [Int16] = []
        var meshDataRevision = 0
        var surfaces: [MeshSurfaceDataKey: MeshSurfaceData] = [:]
        var surfaceSlots: [MeshSurfaceDataKey: MeshSurfaceSlot3D] = [:]
        var surfaceData: [UInt32] = []
        var surfaceDataRevision = 0
        var surfaceMemoryBytes = 0
        var meshDataLayout = 0
        var surfaceDataLayout = 0
        /// What the previous call was given and returned, so that an unchanged frame skips the work. The resolution is
        /// kept without the shared data, which would otherwise make every appended field copy all of it.
        var last: (geometries: [Geometry], placements: [PlacementKey], resolution: Resolution)?
        var collected: Set<OccluderPlacement3D.ID> = []
    }

    /// What of a placement the resolution depends on, besides its geometry.
    private struct PlacementKey: Equatable, Sendable {
        let id: OccluderPlacement3D.ID
        let transform: Transform3D
        let contributesLight: Bool
        let occludes: Bool
    }

    /// Surface materials kept between frames, for ``OccluderPlacement3D/collect(from:around:radius:keeping:materials:)``.
    let materials = SurfaceMaterialCache3D()

    /// The placements of the previous call, which collection keeps a little beyond its radius.
    var collected: Set<OccluderPlacement3D.ID> {
        state.withLock { $0.collected }
    }

    private let cache: MeshDistanceFieldCache
    private let maximumBytes: Int
    private let maximumConcurrentBuilds: Int
    private let maximumSurfaceBytes: Int
    private let schedule: Scheduler
    private let inbox = Inbox()
    private let state = Mutex(State())

    init(
        cache: MeshDistanceFieldCache = MeshDistanceFieldCache(directory: nil),
        maximumBytes: Int = defaultMaximumBytes,
        maximumSurfaceBytes: Int = MeshSurfaceData.maximumSharedBytes,
        maximumConcurrentBuilds: Int = defaultMaximumConcurrentBuilds,
        schedule: @escaping Scheduler = background
    ) {
        self.cache = cache
        self.maximumBytes = maximumBytes
        self.maximumSurfaceBytes = maximumSurfaceBytes
        self.maximumConcurrentBuilds = maximumConcurrentBuilds
        self.schedule = schedule
    }

    /// Takes the placements of the frame, releases what they no longer use, and starts missing builds.
    /// It never waits for a build.
    func resolve(_ placements: [OccluderPlacement3D]) -> Resolution {
        let geometries = placements.map { Geometry($0.part, surface: $0.surface.digest) }
        let keys = placements.map { PlacementKey(id: $0.id, transform: $0.transform, contributesLight: $0.contributesLight, occludes: $0.occludes) }
        let (resolution, jobs) = state.withLock { state in
            if var reused = reusable(state, geometries: geometries, placements: keys) {
                reused.reused = true
                reused.meshData = state.meshData
                reused.surfaceData = state.surfaceData
                return (reused, [Job]())
            }
            state.last = nil
            reconcile(&state, geometries: geometries, placements: placements)
            absorbCompletions(&state)
            let jobs = startBuilds(&state, order: geometries)
            let resolution = assemble(state, geometries: geometries, placements: placements)
            var kept = resolution
            kept.meshData = []
            kept.surfaceData = []
            state.last = (geometries, keys, kept)
            state.collected = Set(keys.map(\.id))
            return (resolution, jobs)
        }
        // Scheduled outside the lock: an injected scheduler may run a job immediately.
        for job in jobs {
            schedule(job)
        }
        return resolution
    }

    /// The previous resolution, when the placements are the same, no build finished and none can start.
    private func reusable(_ state: State, geometries: [Geometry], placements: [PlacementKey]) -> Resolution? {
        guard let last = state.last, last.placements == placements, last.geometries == geometries,
            inbox.completions.withLock({ $0.isEmpty })
        else {
            return nil
        }
        let canStart = state.runningBuilds < maximumConcurrentBuilds && state.sources.values.contains { source in
            if case .queued = source.status {
                return true
            }
            return false
        }
        return canStart ? nil : last.resolution
    }

    private func reconcile(_ state: inout State, geometries: [Geometry], placements: [OccluderPlacement3D]) {
        var referenced: [Geometry: Source] = [:]
        for (geometry, placement) in zip(geometries, placements) where referenced[geometry] == nil {
            referenced[geometry] = state.sources[geometry] ?? Source(part: placement.part, material: placement.surface, status: .queued)
        }
        state.sources = referenced
        var used: Set<MeshDistanceFieldKey> = []
        var usedSurfaces: Set<MeshSurfaceDataKey> = []
        for source in referenced.values {
            if case let .ready(key, _, surface) = source.status {
                used.insert(key)
                surface.map { _ = usedSurfaces.insert($0) }
            }
        }
        if state.surfaces.keys.contains(where: { !usedSurfaces.contains($0) }) {
            state.surfaces = state.surfaces.filter { usedSurfaces.contains($0.key) }
            state.surfaceMemoryBytes = state.surfaces.values.reduce(0) { $0 + $1.byteCount }
            publishSurfaces(&state)
        }
        guard state.fields.keys.contains(where: { !used.contains($0) }) else {
            return
        }
        state.fields = state.fields.filter { used.contains($0.key) }
        state.memoryBytes = state.fields.values.reduce(0) { $0 + Self.byteCount($1) }
        // Released memory may now hold a field that did not fit before.
        let memoryBytes = state.memoryBytes
        state.sources = state.sources.mapValues { source in
            var source = source
            if case let .overBudget(bytes) = source.status, memoryBytes + bytes <= maximumBytes {
                source.status = .queued
            }
            return source
        }
        publishFields(&state)
    }

    private func absorbCompletions(_ state: inout State) {
        let completions = inbox.completions.withLock { queue in
            defer { queue = [] }
            return queue
        }
        guard !completions.isEmpty else {
            return
        }
        for completion in completions {
            state.runningBuilds -= 1
            guard let source = state.sources[completion.geometry] else {
                continue
            }
            switch source.status {
            case .queued, .building:
                break
            case .ready, .overBudget, .failed:
                continue
            }
            switch completion.result {
            case let .success(built):
                let status = store(built, in: &state)
                state.sources[completion.geometry]?.status = status
            case .failure:
                state.sources[completion.geometry]?.status = .failed
            }
        }
        publishFields(&state)
        publishSurfaces(&state)
    }

    private func store(_ built: Built, in state: inout State) -> Status {
        let key = built.field.key
        if state.fields[key] == nil {
            let bytes = Self.byteCount(built.field)
            guard state.memoryBytes + bytes <= maximumBytes else {
                return .overBudget(bytes: bytes)
            }
            state.fields[key] = built.field
            state.memoryBytes += bytes
        }
        var surfaceKey: MeshSurfaceDataKey?
        if let surface = built.surface {
            if state.surfaces[surface.key] != nil {
                surfaceKey = surface.key
            } else if state.surfaceMemoryBytes + surface.byteCount <= maximumSurfaceBytes {
                state.surfaces[surface.key] = surface
                state.surfaceMemoryBytes += surface.byteCount
                surfaceKey = surface.key
            }
        }
        return .ready(key, bounds: built.bounds, surface: surfaceKey)
    }

    /// Surfaces that stay keep their place; new ones are appended, and the data is packed again after a release.
    private func publishSurfaces(_ state: inout State) {
        let added = state.surfaces.keys.filter { state.surfaceSlots[$0] == nil }
        let released = state.surfaceSlots.keys.contains { state.surfaces[$0] == nil }
        guard released || !added.isEmpty else {
            return
        }
        var order = added
        if released {
            state.surfaceSlots = [:]
            state.surfaceData = []
            state.surfaceDataLayout += 1
            order = Array(state.surfaces.keys)
        }
        for key in order.sorted(by: { ($0.high, $0.low) < ($1.high, $1.low) }) {
            guard let surface = state.surfaces[key] else {
                continue
            }
            state.surfaceSlots[key] = MeshSurfaceSlot3D(
                key: key,
                dataOffset: state.surfaceData.count,
                resolution: surface.resolution,
                minimum: surface.minimum,
                voxelSize: surface.voxelSize
            )
            state.surfaceData.append(contentsOf: surface.colour)
            state.surfaceData.append(contentsOf: surface.emission)
        }
        state.surfaceDataRevision += 1
    }

    private func publishFields(_ state: inout State) {
        let fields = state.fields
        inbox.fields.withLock { $0 = fields }
        let added = fields.keys.filter { state.slots[$0] == nil }
        let released = state.slots.keys.contains { fields[$0] == nil }
        guard released || !added.isEmpty else {
            return
        }
        var order = added
        if released {
            // A released field leaves a gap, so the data is packed again.
            state.slots = [:]
            state.meshData = []
            state.meshDataLayout += 1
            order = Array(fields.keys)
        }
        // Fields that stay keep their place; new ones are appended.
        for key in order.sorted(by: { ($0.high, $0.low) < ($1.high, $1.low) }) {
            guard let field = fields[key] else {
                continue
            }
            state.slots[key] = MeshDistanceFieldSlot3D(
                key: key,
                dataOffset: state.meshData.count,
                resolution: field.resolution,
                minimum: field.minimum,
                voxelSize: field.voxelSize,
                range: field.range
            )
            state.meshData.append(contentsOf: field.samples)
            if state.meshData.count % 2 != 0 {
                state.meshData.append(0)
            }
        }
        state.meshDataRevision += 1
    }

    private func startBuilds(_ state: inout State, order: [Geometry]) -> [Job] {
        var jobs: [Job] = []
        for geometry in order where state.runningBuilds < maximumConcurrentBuilds {
            guard let source = state.sources[geometry], case .queued = source.status else {
                continue
            }
            let part = source.part
            let material = source.material
            guard part.indexCount / 3 <= MeshDistanceField.maximumSourceTriangles else {
                state.sources[geometry]?.status = .failed
                continue
            }
            state.sources[geometry]?.status = .building
            state.runningBuilds += 1
            jobs.append { [cache, inbox] in
                let result = Self.build(part, material: material, cache: cache, inbox: inbox)
                inbox.completions.withLock { $0.append(Completion(geometry: geometry, part: part, result: result)) }
            }
        }
        return jobs
    }

    private static func build(_ part: Mesh.Part, material: SurfaceMaterial3D, cache: MeshDistanceFieldCache, inbox: Inbox) -> Result<Built, MeshDistanceFieldError> {
        let positions = part.meshDescriptor.positions.elements
        let count = min(part.indexCount, part.meshDescriptor.indicies.count)
        let indices = Array(part.meshDescriptor.indicies.prefix(count - count % 3))
        do {
            let key = MeshDistanceFieldKey(positions: positions, indices: indices)
            // Equal geometry in other buffers reuses the field that is already loaded.
            let field = try inbox.fields.withLock { $0[key] } ?? cache.field(positions: positions, indices: indices).field
            // The builder has validated that every index is in range.
            var minimum = positions[Int(indices[0])]
            var maximum = minimum
            for index in indices {
                let position = positions[Int(index)]
                minimum = min(minimum, position)
                maximum = max(maximum, position)
            }
            // A surface that cannot be baked only costs its colour: the placement still blocks light.
            let surface = try? cache.surface(
                positions: positions,
                textureCoordinates: part.meshDescriptor.textureCoordinates?.elements ?? [],
                indices: indices,
                parts: [
                    MeshSurfacePart(
                        firstIndex: 0,
                        indexCount: indices.count,
                        colour: material.colour,
                        thumbnail: material.thumbnail,
                        emission: material.emission
                    )
                ]
            ).surface
            return .success(Built(field: field, bounds: AABB(min: minimum, max: maximum), surface: surface))
        } catch let error as MeshDistanceFieldError {
            return .failure(error)
        } catch {
            return .failure(.invalidField(String(describing: error)))
        }
    }

    /// Samples are 16-bit and each field starts on a four byte boundary.
    private static func byteCount(_ field: MeshDistanceField) -> Int {
        (field.samples.count + field.samples.count % 2) * MemoryLayout<Int16>.stride
    }

    private func assemble(_ state: State, geometries: [Geometry], placements: [OccluderPlacement3D]) -> Resolution {
        var resolution = Resolution(
            memoryBytes: state.memoryBytes,
            meshData: state.meshData,
            meshDataRevision: state.meshDataRevision,
            surfaceData: state.surfaceData,
            surfaceDataRevision: state.surfaceDataRevision,
            surfaceMemoryBytes: state.surfaceMemoryBytes,
            meshDataLayout: state.meshDataLayout,
            surfaceDataLayout: state.surfaceDataLayout
        )
        var represented: Set<MeshDistanceFieldKey> = []
        for source in state.sources.values {
            switch source.status {
            case .queued, .building:
                resolution.pendingMeshes += 1
            case .overBudget, .failed:
                resolution.excludedMeshes += 1
            case let .ready(key, _, surface):
                represented.insert(key)
                if surface == nil {
                    resolution.surfacelessMeshes += 1
                }
            }
        }
        resolution.representedMeshes = represented.count

        for (geometry, placement) in zip(geometries, placements) {
            guard case let .ready(key, bounds, surfaceKey) = state.sources[geometry]?.status, let slot = state.slots[key] else {
                continue
            }
            resolution.instances.append(
                SceneDistanceFieldInstance3D(
                    id: placement.id,
                    transform: placement.transform,
                    bounds: MeshVisibility3DMath.transformed(bounds, by: placement.transform),
                    field: slot,
                    surface: surfaceKey.flatMap { state.surfaceSlots[$0] },
                    contributesLight: placement.contributesLight,
                    occludes: placement.occludes
                )
            )
        }
        return resolution
    }
}
