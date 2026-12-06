import AdaAssets
import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Foundation
import Math
import Synchronization

/// One mesh part of one placement that may block sky light.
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

    /// Opaque and alpha-tested static triangle parts, before any camera culling or level of detail selection.
    static func collect(from sources: [Mesh3DRenderSource]) -> [Self] {
        var placements: [Self] = []
        for source in sources {
            guard source.occludes, source.skinningBuffer == nil, source.morphBuffers.isEmpty, !source.mesh.hasMorphTargets else {
                continue
            }
            for (modelIndex, model) in source.mesh.models.enumerated() {
                for (partIndex, part) in model.parts.enumerated() where occludes(part, of: source) {
                    let key = Mesh3DRenderSource.morphKey(model: modelIndex, part: partIndex)
                    if let instances = source.instances {
                        for instance in instances {
                            let id = ID(entity: source.entity, part: key, instance: instance.id)
                            placements.append(Self(id: id, part: part, transform: source.transform * instance.transform))
                        }
                    } else {
                        let id = ID(entity: source.entity, part: key, instance: nil)
                        placements.append(Self(id: id, part: part, transform: source.transform))
                    }
                }
            }
        }
        return placements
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

/// A placement whose mesh field is ready.
struct SceneDistanceFieldInstance3D: Equatable, Sendable {
    let id: OccluderPlacement3D.ID
    let transform: Transform3D
    let bounds: AABB
    let field: MeshDistanceFieldSlot3D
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
        /// Bytes of the shared mesh data.
        var memoryBytes = 0
        /// The samples of every loaded field, addressed by ``MeshDistanceFieldSlot3D/dataOffset``.
        var meshData: [Int16] = []
        /// Changes whenever ``meshData`` changes.
        var meshDataRevision = 0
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

        init(_ part: Mesh.Part) {
            vertices = ObjectIdentifier(part.vertexBuffer)
            indices = ObjectIdentifier(part.indexBuffer)
            indexCount = part.indexCount
        }
    }

    private struct Built: Sendable {
        let field: MeshDistanceField
        /// The bounds of the indexed vertices, without the padding of the sampled grid.
        let bounds: AABB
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
        case ready(MeshDistanceFieldKey, bounds: AABB)
        case overBudget(bytes: Int)
        case failed
    }

    private struct Source: Sendable {
        let part: Mesh.Part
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
    }

    private let cache: MeshDistanceFieldCache
    private let maximumBytes: Int
    private let maximumConcurrentBuilds: Int
    private let schedule: Scheduler
    private let inbox = Inbox()
    private let state = Mutex(State())

    init(
        cache: MeshDistanceFieldCache = MeshDistanceFieldCache(directory: nil),
        maximumBytes: Int = defaultMaximumBytes,
        maximumConcurrentBuilds: Int = defaultMaximumConcurrentBuilds,
        schedule: @escaping Scheduler = background
    ) {
        self.cache = cache
        self.maximumBytes = maximumBytes
        self.maximumConcurrentBuilds = maximumConcurrentBuilds
        self.schedule = schedule
    }

    /// Takes the placements of the frame, releases what they no longer use, and starts missing builds.
    /// It never waits for a build.
    func resolve(_ placements: [OccluderPlacement3D]) -> Resolution {
        let geometries = placements.map { Geometry($0.part) }
        let (resolution, jobs) = state.withLock { state in
            reconcile(&state, geometries: geometries, placements: placements)
            absorbCompletions(&state)
            let jobs = startBuilds(&state, order: geometries)
            return (assemble(state, geometries: geometries, placements: placements), jobs)
        }
        // Scheduled outside the lock: an injected scheduler may run a job immediately.
        for job in jobs {
            schedule(job)
        }
        return resolution
    }

    private func reconcile(_ state: inout State, geometries: [Geometry], placements: [OccluderPlacement3D]) {
        var referenced: [Geometry: Source] = [:]
        for (geometry, placement) in zip(geometries, placements) where referenced[geometry] == nil {
            referenced[geometry] = state.sources[geometry] ?? Source(part: placement.part, status: .queued)
        }
        state.sources = referenced
        var used: Set<MeshDistanceFieldKey> = []
        for source in referenced.values {
            if case let .ready(key, _) = source.status {
                used.insert(key)
            }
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
        return .ready(key, bounds: built.bounds)
    }

    private func publishFields(_ state: inout State) {
        let fields = state.fields
        inbox.fields.withLock { $0 = fields }
        guard state.slots.count != fields.count || fields.keys.contains(where: { state.slots[$0] == nil }) else {
            return
        }
        state.slots = [:]
        state.meshData = []
        for (key, field) in fields.sorted(by: { ($0.key.high, $0.key.low) < ($1.key.high, $1.key.low) }) {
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
            guard part.indexCount / 3 <= MeshDistanceField.maximumSourceTriangles else {
                state.sources[geometry]?.status = .failed
                continue
            }
            state.sources[geometry]?.status = .building
            state.runningBuilds += 1
            jobs.append { [cache, inbox] in
                let result = Self.build(part, cache: cache, inbox: inbox)
                inbox.completions.withLock { $0.append(Completion(geometry: geometry, part: part, result: result)) }
            }
        }
        return jobs
    }

    private static func build(_ part: Mesh.Part, cache: MeshDistanceFieldCache, inbox: Inbox) -> Result<Built, MeshDistanceFieldError> {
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
            return .success(Built(field: field, bounds: AABB(min: minimum, max: maximum)))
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
        var resolution = Resolution(memoryBytes: state.memoryBytes, meshData: state.meshData, meshDataRevision: state.meshDataRevision)
        var represented: Set<MeshDistanceFieldKey> = []
        for source in state.sources.values {
            switch source.status {
            case .queued, .building:
                resolution.pendingMeshes += 1
            case .overBudget, .failed:
                resolution.excludedMeshes += 1
            case let .ready(key, _):
                represented.insert(key)
            }
        }
        resolution.representedMeshes = represented.count

        for (geometry, placement) in zip(geometries, placements) {
            guard case let .ready(key, bounds) = state.sources[geometry]?.status, let slot = state.slots[key] else {
                continue
            }
            resolution.instances.append(
                SceneDistanceFieldInstance3D(
                    id: placement.id,
                    transform: placement.transform,
                    bounds: MeshVisibility3DMath.transformed(bounds, by: placement.transform),
                    field: slot
                )
            )
        }
        return resolution
    }
}
