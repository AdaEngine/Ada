@_spi(Internal) import AdaApp
@testable import AdaAssets
@testable import AdaCorePipelines
import AdaEngine
@_spi(Internal) @testable import AdaRender
@testable import AdaScene
import Synchronization
import Testing

/// Stands in for the background executor, so a test decides when field builds finish.
private final class ManualBuilds: Sendable {
    private let jobs = Mutex<[MeshDistanceFieldRegistry3D.Job]>([])

    var queued: Int { jobs.withLock { $0.count } }

    func schedule(_ job: @escaping MeshDistanceFieldRegistry3D.Job) {
        jobs.withLock { $0.append(job) }
    }

    func runAll() {
        let pending = jobs.withLock { queue in
            defer { queue = [] }
            return queue
        }
        for job in pending {
            job()
        }
    }

    func registry(
        maximumBytes: Int = MeshDistanceFieldRegistry3D.defaultMaximumBytes,
        maximumSurfaceBytes: Int = MeshSurfaceData.maximumSharedBytes
    ) -> MeshDistanceFieldRegistry3D {
        MeshDistanceFieldRegistry3D(maximumBytes: maximumBytes, maximumSurfaceBytes: maximumSurfaceBytes) { [self] job in schedule(job) }
    }
}

@MainActor
@Suite("Scene distance field", .serialized)
struct SceneDistanceField3DTests {
    @Test("Adding light-only geometry preserves the blocking field and keeps other views independent")
    func lightOnlyStoragePromotion() async throws {
        let (app, _) = try await makeApp()
        let world = app.main
        let view = world.spawn().id
        var resources = SceneDistanceFieldResources3D()
        let empty = resources.volumes(view: view)
        let full = resources.volumes(view: view, needsLightOnly: true)
        #expect(full.needsLightOnlyClear)
        #expect(full.levels[0] === empty.levels[0])
        #expect(full.albedo[0] === empty.albedo[0])
        #expect(full.lightOnly.allSatisfy { $0.width == SceneDistanceField3D.resolution })
        #expect(full.distanceBytes == SceneDistanceFieldResources3D.bytesPerView)
        #expect(full.distanceBytes - empty.distanceBytes == 32 * 1024 * 1024 - MemoryLayout<Float>.stride)
        let retained = resources.volumes(view: view)
        #expect(retained.lightOnly[0] === full.lightOnly[0])
        let other = resources.volumes(view: world.spawn().id)
        #expect(!other.hasLightOnlyStorage)
    }

    // MARK: - Geometry selection

    @Test("Opaque and alpha-tested triangle parts occlude; blended and non-triangle parts do not")
    func materialAndTopologySelection() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube()
        let masked = PBRMaterial(), blended = PBRMaterial()
        masked.alphaMode = .mask
        blended.alphaMode = .blend
        let opaque = spawn(app, mesh: mesh, material: PBRMaterial())
        let tested = spawn(app, mesh: mesh, material: masked)
        _ = spawn(app, mesh: mesh, material: blended)
        _ = spawn(app, mesh: lines(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        #expect(Set(placements.map(\.id.entity)) == [opaque.id, tested.id])
    }

    @Test("The opt-out is taken from the entity or its nearest ancestor and follows runtime changes")
    func optOut() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let parent = spawn(app, mesh: mesh, material: material)
        parent.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false)
        let child = spawn(app, mesh: mesh, material: material)
        parent.addChild(child)
        let restored = spawn(app, mesh: mesh, material: material)
        restored.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D()
        child.addChild(restored)
        let other = spawn(app, mesh: mesh, material: material)
        await render.runScheduler(.extract)
        let first = OccluderPlacement3D.collect(from: try sources(render))
        #expect(Set(first.map(\.id.entity)) == [restored.id, other.id])

        parent.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D()
        await render.runScheduler(.extract)
        let second = OccluderPlacement3D.collect(from: try sources(render))
        #expect(Set(second.map(\.id.entity)) == [parent.id, child.id, restored.id, other.id])
    }

    @Test("Geometry that lights its neighbours without occluding is collected as not occluding; with neither it is left out")
    func lightOnlyGeometry() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let lightOnly = spawn(app, mesh: mesh, material: material)
        lightOnly.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
        let neither = spawn(app, mesh: mesh, material: material)
        neither.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: false)
        let both = spawn(app, mesh: mesh, material: material)
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        #expect(Set(placements.map(\.id.entity)) == [lightOnly.id, both.id])
        #expect(placements.first { $0.id.entity == lightOnly.id }.map { !$0.occludes && $0.contributesLight } == true)
        #expect(placements.first { $0.id.entity == both.id }.map { $0.occludes && $0.contributesLight } == true)
    }

    @Test("Not lighting the neighbours is taken from the entity or its nearest ancestor and keeps the geometry occluding")
    func lightContributionOptOut() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let parent = spawn(app, mesh: mesh, material: material)
        parent.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(contributesLight: false)
        let child = spawn(app, mesh: mesh, material: material)
        parent.addChild(child)
        let restored = spawn(app, mesh: mesh, material: material)
        restored.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D()
        child.addChild(restored)
        let other = spawn(app, mesh: mesh, material: material)
        await render.runScheduler(.extract)
        func contributors() throws -> Set<Entity.ID> {
            Set(try sources(render).filter(\.contributesLight).map(\.entity))
        }
        #expect(Set(OccluderPlacement3D.collect(from: try sources(render)).map(\.id.entity)) == [parent.id, child.id, restored.id, other.id])
        #expect(try contributors() == [restored.id, other.id])

        parent.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D()
        await render.runScheduler(.extract)
        #expect(try contributors() == [parent.id, child.id, restored.id, other.id])
    }

    @Test("Skinned, morphed and terrain geometry do not occlude")
    func deformedAndTerrainGeometry() async throws {
        let (app, render) = try await makeApp()
        let plain = spawn(app, mesh: cube(), material: PBRMaterial())
        let terrain = spawn(app, mesh: cube(), material: PBRMaterial())
        terrain.components[TerrainTile3DComponent.self] = TerrainTile3DComponent(coordinate: .init(x: 0, z: 0))
        await render.runScheduler(.extract)
        var extracted = try sources(render)
        #expect(OccluderPlacement3D.collect(from: extracted).map(\.id.entity) == [plain.id])

        let buffer = unsafe RenderEngine.shared.renderDevice.createUniformBuffer(length: 64, binding: 0)
        var skinned = try #require(extracted.first { $0.entity == plain.id })
        skinned.skinningBuffer = buffer
        var morphed = try #require(extracted.first { $0.entity == plain.id })
        morphed.morphBuffers = [Mesh3DRenderSource.morphKey(model: 0, part: 0): buffer]
        extracted = [skinned, morphed]
        #expect(OccluderPlacement3D.collect(from: extracted).isEmpty)
    }

    // MARK: - Mesh field registry

    @Test("Only placements within the radius of a camera are collected, whole far sources included")
    func collectsPlacementsNearCamerasOnly() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let nearby = spawn(app, mesh: mesh, material: material)
        let distant = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: Transform3D(translation: [500, 0, 0]))
        }
        let scattered = app.main.spawn {
            Mesh3DInstancesComponent(
                mesh: mesh,
                materials: [material],
                instances: [0, 50, 400, 900].enumerated().map { index, x in
                    Mesh3DInstance(id: UInt64(index), transform: Transform3D(translation: [Float(x), 0, 0]))
                }
            )
            GlobalTransform(matrix: .identity)
        }
        await render.runScheduler(.extract)
        let extracted = try sources(render)
        #expect(OccluderPlacement3D.collect(from: extracted).count == 6)

        let near = OccluderPlacement3D.collect(from: extracted, around: [.zero], radius: 64)
        #expect(Set(near.map(\.id.entity)) == [nearby.id, scattered.id])
        #expect(!near.contains { $0.id.entity == distant.id })
        #expect(near.filter { $0.id.entity == scattered.id }.compactMap(\.id.instance).sorted() == [0, 1])

        // A large source list takes the parallel bounds path where supported. The same
        // survivors, including instances, must reach the cache in exactly the original order.
        let far = try #require(extracted.first { $0.entity == distant.id })
        let padding = Array(repeating: far, count: 8192)
        let padded = padding + extracted + padding + extracted
        let ordered = OccluderPlacement3D.collect(from: padded, around: [.zero], radius: 64)
        #expect(ordered.map(\.id) == (near + near).map(\.id))

        // Another view brings its own surroundings into the set.
        let both = OccluderPlacement3D.collect(from: extracted, around: [.zero, [500, 0, 0]], radius: 64)
        #expect(both.contains { $0.id.entity == distant.id })
        #expect(OccluderPlacement3D.collect(from: extracted, around: [], radius: 64).isEmpty)
    }

    @Test("A placement already collected stays until it is clearly beyond the radius")
    func collectionKeepsPlacementsNearTheEdge() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        // The nearest points of the cubes lie 0.2 and 1.5 metres beyond the radius of 10.
        let edge = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: Transform3D(translation: [10.7, 0, 0]))
        }
        let beyond = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: Transform3D(translation: [12, 0, 0]))
        }
        await render.runScheduler(.extract)
        let extracted = try sources(render)
        #expect(OccluderPlacement3D.collect(from: extracted, around: [.zero], radius: 10).isEmpty, "Neither enters.")
        let kept = Set(OccluderPlacement3D.collect(from: extracted).map(\.id))
        let collected = OccluderPlacement3D.collect(from: extracted, around: [.zero], radius: 10, keeping: kept)
        #expect(Set(collected.map(\.id.entity)) == [edge.id], "Only the one within the margin stays.")
        _ = beyond
    }

    @Test("Surface materials are read once and again only when they change")
    func surfaceMaterialsAreReused() {
        let cache = SurfaceMaterialCache3D()
        let material = PBRMaterial()
        material.baseColorFactor = [0.2, 0.4, 0.6, 1]
        let first = cache.surface(for: material)
        let second = cache.surface(for: material)
        #expect(first == second)
        #expect(cache.computed == 1)
        material.baseColorFactor = [1, 0, 0, 1]
        #expect(cache.surface(for: material).colour == [1, 0, 0, 1])
        #expect(cache.computed == 2)
    }

    @Test("An unchanged set of placements reuses the previous resolution")
    func unchangedPlacementsAreReused() async throws {
        let (app, render) = try await makeApp()
        let entity = spawn(app, mesh: cube(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let builds = ManualBuilds()
        let registry = builds.registry()
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        _ = registry.resolve(placements)
        builds.runAll()
        let ready = registry.resolve(placements)
        #expect(!ready.reused, "A completed build changes the resolution.")
        let again = registry.resolve(placements)
        #expect(again.reused)
        #expect(again.instances == ready.instances)
        #expect(again.meshData == ready.meshData && !again.meshData.isEmpty, "A reused resolution carries the current data.")
        entity.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [1, 0, 0]))
        await render.runScheduler(.extract)
        #expect(!registry.resolve(OccluderPlacement3D.collect(from: try sources(render))).reused, "A moved placement is not reused.")
    }

    @Test("A mesh whose surface data is over budget blocks light, stays out of the cache and is reported")
    func surfacelessMeshesAreReported() async throws {
        let (app, render) = try await makeApp()
        _ = spawn(app, mesh: cube(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let builds = ManualBuilds()
        let registry = builds.registry(maximumSurfaceBytes: 0)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        _ = registry.resolve(placements)
        builds.runAll()
        let resolution = registry.resolve(placements)
        let instance = try #require(resolution.instances.first, "The mesh still blocks light.")
        // Without surface data, the colour pass writes nothing for it, so it neither reflects nor emits.
        #expect(instance.surface == nil)
        #expect(resolution.surfacelessMeshes == 1)
        #expect(resolution.excludedMeshes == 0)
    }

    @Test("Mesh data is only appended until a release packs it again")
    func meshDataLayoutChangesOnlyWhenPacked() async throws {
        let (app, render) = try await makeApp()
        let material = PBRMaterial()
        let builds = ManualBuilds()
        let registry = builds.registry()
        func resolve() throws -> MeshDistanceFieldRegistry3D.Resolution {
            let placements = OccluderPlacement3D.collect(from: try sources(render))
            _ = registry.resolve(placements)
            builds.runAll()
            return registry.resolve(placements)
        }
        let first = spawn(app, mesh: cube(size: [1, 1, 1]), material: material)
        await render.runScheduler(.extract)
        let one = try resolve()
        _ = spawn(app, mesh: cube(size: [2, 1, 1]), material: material)
        await render.runScheduler(.extract)
        let two = try resolve()
        #expect(two.meshDataRevision != one.meshDataRevision)
        #expect(two.meshDataLayout == one.meshDataLayout, "A new field is appended.")
        #expect(Array(two.meshData.prefix(one.meshData.count)) == one.meshData)
        app.main.removeEntity(first)
        await render.runScheduler(.extract)
        let packed = try resolve()
        #expect(packed.meshDataLayout != two.meshDataLayout, "A release packs the data again.")
    }

    @Test("Instances of one mesh share one background build and stay pending until it finishes")
    func instancesShareOneBuild() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        _ = spawn(app, mesh: mesh, material: material)
        let batch = app.main.spawn {
            Mesh3DInstancesComponent(
                mesh: mesh,
                materials: [material],
                instances: (0..<3).map { Mesh3DInstance(id: UInt64($0), transform: Transform3D(translation: [Float($0) + 1, 0, 0])) }
            )
            GlobalTransform(matrix: Transform3D(scale: [2, 2, 2]))
        }
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        #expect(placements.count == 4)

        let builds = ManualBuilds()
        let registry = builds.registry()
        let pending = registry.resolve(placements)
        #expect(pending.instances.isEmpty)
        #expect(pending.pendingMeshes == 1)
        #expect(builds.queued == 1)
        builds.runAll()
        let ready = registry.resolve(placements)
        #expect(ready.instances.count == 4)
        #expect(ready.representedMeshes == 1)
        #expect(ready.pendingMeshes == 0)
        #expect(ready.memoryBytes > 0)
        #expect(builds.queued == 0)
        let first = try #require(ready.instances.first { $0.id.entity == batch.id && $0.id.instance == 0 })
        #expect(abs(first.bounds.center.x - 2) < 0.001)
        #expect(abs(first.bounds.halfExtents.x - 1) < 0.001)
    }

    @Test("Identical geometry in separate buffers stores one field")
    func sameContentSharesOneField() async throws {
        let (app, render) = try await makeApp()
        let single = spawn(app, mesh: cube(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let builds = ManualBuilds()
        let registry = builds.registry()
        _ = registry.resolve(OccluderPlacement3D.collect(from: try sources(render)))
        builds.runAll()
        let alone = registry.resolve(OccluderPlacement3D.collect(from: try sources(render)))
        #expect(alone.memoryBytes > 0)

        let copy = spawn(app, mesh: cube(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        _ = registry.resolve(placements)
        builds.runAll()
        let both = registry.resolve(placements)
        #expect(Set(both.instances.map(\.id.entity)) == [single.id, copy.id])
        #expect(both.representedMeshes == 1)
        #expect(both.memoryBytes == alone.memoryBytes)
    }

    @Test("A field that completes later does not move the data of the fields that are already loaded")
    func lateFieldsKeepOffsets() async throws {
        let (app, render) = try await makeApp()
        let material = PBRMaterial()
        let builds = ManualBuilds()
        let registry = builds.registry()
        var entities: [Entity.ID] = []
        var offsets: [Entity.ID: Int] = [:]
        for index in 0..<5 {
            entities.append(spawn(app, mesh: cube(size: [1 + Float(index), 1, 1]), material: material).id)
            await render.runScheduler(.extract)
            let placements = OccluderPlacement3D.collect(from: try sources(render))
            _ = registry.resolve(placements)
            builds.runAll()
            let resolution = registry.resolve(placements)
            #expect(resolution.instances.count == index + 1)
            for instance in resolution.instances {
                if let known = offsets[instance.id.entity] {
                    #expect(instance.field.dataOffset == known, "field \(instance.id.entity) moved after mesh \(index)")
                }
                offsets[instance.id.entity] = instance.field.dataOffset
            }
        }
        #expect(Set(offsets.keys) == Set(entities))
    }

    @Test("At most two fields build at once")
    func buildConcurrencyIsBounded() async throws {
        let (app, render) = try await makeApp()
        for size in [Float(1), 2, 3] {
            _ = spawn(app, mesh: cube(size: [size, 1, 1]), material: PBRMaterial())
        }
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        let builds = ManualBuilds()
        let registry = builds.registry()
        #expect(registry.resolve(placements).pendingMeshes == 3)
        #expect(builds.queued == 2)
        _ = registry.resolve(placements)
        #expect(builds.queued == 2)
        builds.runAll()
        _ = registry.resolve(placements)
        #expect(builds.queued == 1)
    }

    @Test("Fields of removed or edited meshes are released and built again when they return")
    func releaseAndRebuild() async throws {
        let (app, render) = try await makeApp()
        let entity = spawn(app, mesh: cube(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let original = OccluderPlacement3D.collect(from: try sources(render))
        let builds = ManualBuilds()
        let registry = builds.registry()
        _ = registry.resolve(original)
        builds.runAll()
        let built = registry.resolve(original)
        let oldKey = try #require(built.instances.first).field.key

        entity.components[Mesh3DComponent.self] = Mesh3DComponent(mesh: cube(size: [2, 1, 1]), materials: [PBRMaterial()])
        await render.runScheduler(.extract)
        let edited = OccluderPlacement3D.collect(from: try sources(render))
        #expect(registry.resolve(edited).instances.isEmpty)
        builds.runAll()
        let rebuilt = registry.resolve(edited)
        #expect(try #require(rebuilt.instances.first).field.key != oldKey)
        #expect(rebuilt.representedMeshes == 1)

        let empty = registry.resolve([])
        #expect(empty.instances.isEmpty)
        #expect(empty.memoryBytes == 0)
        #expect(registry.resolve(edited).pendingMeshes == 1)
        #expect(builds.queued == 1)
    }

    @Test("Fields over the memory budget and invalid geometry are excluded and not rebuilt every frame")
    func exclusions() async throws {
        let (app, render) = try await makeApp()
        _ = spawn(app, mesh: cube(), material: PBRMaterial())
        _ = spawn(app, mesh: invalid(), material: PBRMaterial())
        await render.runScheduler(.extract)
        let placements = OccluderPlacement3D.collect(from: try sources(render))
        let builds = ManualBuilds()
        let registry = builds.registry(maximumBytes: 1_024)
        _ = registry.resolve(placements)
        builds.runAll()
        let result = registry.resolve(placements)
        #expect(result.instances.isEmpty)
        #expect(result.excludedMeshes == 2)
        #expect(result.pendingMeshes == 0)
        #expect(result.memoryBytes == 0)
        #expect(builds.queued == 0)
    }

    // MARK: - Camera levels and bricks

    @Test("The first fill is spread over frames and a stationary camera updates nothing afterwards")
    func firstFillIsBounded() {
        var field = SceneDistanceField3D()
        let camera = Vector3(0.1, 0.1, 0.1)
        let first = field.update(camera: camera, instances: [])
        #expect(first.bricks.count == 512)
        #expect(first.pendingBricks == 4 * 4_096 - 512)
        #expect(Set(first.bricks.map(\.level)) == [0, 1, 2, 3])
        #expect(first.bricks.first?.level == 0)
        #expect(first.bricks.first?.coordinate == SIMD3<Int>(0, 0, 0))

        var visited = Set(first.bricks.map { "\($0.level) \($0.coordinate)" })
        for brick in drain(&field, camera: camera, instances: []) {
            #expect(visited.insert("\(brick.level) \(brick.coordinate)").inserted)
        }
        #expect(visited.count == 4 * 4_096)
        let idle = field.update(camera: camera, instances: [])
        #expect(idle.bricks.isEmpty)
        #expect(idle.pendingBricks == 0)
    }

    @Test("Crossing one brick boundary refreshes only the slab that entered the finest level")
    func scrolling() {
        var field = SceneDistanceField3D()
        _ = drain(&field, camera: [0.1, 0.1, 0.1], instances: [])
        let moved = field.update(camera: [0.9, 0.1, 0.1], instances: [])
        #expect(moved.bricks.count == 256)
        #expect(moved.pendingBricks == 0)
        #expect(moved.bricks.allSatisfy { $0.level == 0 && $0.coordinate.x == 8 && $0.storage.x == 8 })
        #expect(moved.bricks.allSatisfy { (0..<16).contains($0.storage.y) && (0..<16).contains($0.storage.z) })
    }

    @Test("Moving and removing an instance refreshes only the bricks around it")
    func instanceChanges() {
        var field = SceneDistanceField3D()
        let camera = Vector3(0.1, 0.1, 0.1)
        let start = instance(1, at: [2, 0, 0])
        _ = drain(&field, camera: camera, instances: [start])

        let end = instance(1, at: [3, 0, 0])
        let moved = field.update(camera: camera, instances: [end])
        #expect(!moved.bricks.isEmpty)
        #expect(moved.pendingBricks == 0)
        #expect(moved.bricks.allSatisfy { touches($0, start) || touches($0, end) })
        #expect(moved.bricks.contains { $0.level == 0 && $0.instances == [0] })

        let removed = field.update(camera: camera, instances: [])
        #expect(!removed.bricks.isEmpty)
        #expect(removed.bricks.allSatisfy { touches($0, end) && $0.instances.isEmpty })
    }

    @Test("Changing whether an instance blocks or lights, or the arrival of its surface data, refreshes the bricks around it")
    func participationChanges() {
        let camera = Vector3(0.1, 0.1, 0.1)
        let start = instance(1, at: [2, 0, 0])
        let surface = MeshSurfaceSlot3D(
            key: MeshSurfaceDataKey(high: 2, low: 2),
            dataOffset: 0,
            resolution: SIMD3<Int>(4, 4, 4),
            minimum: [-0.5, -0.5, -0.5],
            voxelSize: 0.25
        )
        var lightOnly = start
        lightOnly.occludes = false
        var dark = start
        dark.contributesLight = false
        var surfaced = start
        surfaced.surface = surface
        for changed in [lightOnly, dark, surfaced] {
            var field = SceneDistanceField3D()
            _ = drain(&field, camera: camera, instances: [start])
            let update = field.update(camera: camera, instances: [changed])
            #expect(update.bricks.contains { $0.level == 0 && $0.instances == [0] })
            #expect(update.bricks.allSatisfy { touches($0, start) })
        }
        // A new place of the surface data inside the shared buffer changes nothing that a brick stores.
        var field = SceneDistanceField3D()
        _ = drain(&field, camera: camera, instances: [surfaced])
        var moved = surfaced
        moved.surface = MeshSurfaceSlot3D(
            key: surface.key, dataOffset: 64, resolution: surface.resolution, minimum: surface.minimum, voxelSize: surface.voxelSize
        )
        #expect(field.update(camera: camera, instances: [moved]).bricks.isEmpty)
    }

    @Test("Instances over the budget are dropped farthest first and counted")
    func instanceBudget() {
        var field = SceneDistanceField3D(maximumInstances: 2)
        let update = field.update(camera: .zero, instances: [instance(1, at: [10, 0, 0]), instance(2, at: [1, 0, 0]), instance(3, at: [5, 0, 0])])
        #expect(update.droppedInstances == 1)
        #expect(Set(update.instances.map(\.id.entity)) == [2, 3])
    }

    @Test("A view keeps its field across a resize and releases it when the method stops or the view is removed")
    func viewRelease() {
        let views = SceneDistanceField3DViews()
        let size = SizeInt(width: 640, height: 360)
        let first = views.update(view: 7, camera: .zero, instances: [], screenSize: size)
        #expect(first.reallocatesScreenResources)
        #expect(first.field.bricks.count == 512)
        for _ in 0..<64 {
            _ = views.update(view: 7, camera: .zero, instances: [], screenSize: size)
        }
        let resized = views.update(view: 7, camera: .zero, instances: [], screenSize: SizeInt(width: 320, height: 180))
        #expect(resized.reallocatesScreenResources)
        #expect(resized.field.bricks.isEmpty)
        #expect(views.activeViews == [7])

        views.retain([])
        #expect(views.activeViews.isEmpty)
        let again = views.update(view: 7, camera: .zero, instances: [], screenSize: size)
        #expect(again.reallocatesScreenResources)
        #expect(again.field.bricks.count == 512)
    }

    // MARK: - Helpers

    private func makeApp() async throws -> (AppWorlds, World) {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(Model3DPlugin())
        try await app.build()
        let render = try #require(app.getSubworldBuilder(by: .renderWorld)?.main)
        render.insertResource(MainWorld(world: app.main))
        return (app, render)
    }

    private func sources(_ world: World) throws -> [Mesh3DRenderSource] {
        try #require(world.getResource(ExtractedMesh3DSources.self)).meshes
    }

    private func spawn(_ app: AppWorlds, mesh: Mesh, material: PBRMaterial) -> Entity {
        app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: .identity)
        }
    }

    private func cube(size: Vector3 = .one) -> Mesh {
        Mesh.generateCube(size: size, renderDevice: unsafe RenderEngine.shared.renderDevice)
    }

    private func lines() -> Mesh {
        var descriptor = MeshDescriptor(name: "lines")
        descriptor.positions = MeshBuffer([Vector3(0, 0, 0), Vector3(1, 0, 0)])
        descriptor.indicies = [0, 1]
        descriptor.primitiveTopology = .lineList
        return Mesh.generate(from: [descriptor], renderDevice: unsafe RenderEngine.shared.renderDevice)
    }

    private func invalid() -> Mesh {
        var descriptor = MeshDescriptor(name: "invalid")
        descriptor.positions = MeshBuffer([Vector3(.nan, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
        descriptor.indicies = [0, 1, 2]
        return Mesh.generate(from: [descriptor], renderDevice: unsafe RenderEngine.shared.renderDevice)
    }

    @Test("Sparse and dense updates keep instance order across the wrapping volume")
    func assignmentMatchesBounds() {
        var field = SceneDistanceField3D()
        let camera: Vector3 = [-12.77, -0.07, 0.13]
        var instances = [
            instance(1, at: [-12.91, -0.03, 0.11], halfExtent: 30),
            instance(2, at: [-13.03, 0.01, 0.03]),
            instance(3, at: [-12.41, 0.04, 0.22])
        ]
        let first = field.update(camera: camera, instances: instances)
        _ = drain(&field, camera: camera, instances: instances)
        instances[2] = instance(3, at: [-13.24, -0.03, 0.22])
        let sparse = field.update(camera: camera, instances: instances)
        #expect(!sparse.bricks.isEmpty && sparse.bricks.count < first.bricks.count)
        for update in [first, sparse] {
            for brick in update.bricks {
                let expected = update.instances.indices.filter { touches(brick, update.instances[$0]) }
                #expect(brick.instances == expected)
            }
        }
    }

    private func instance(_ entity: Entity.ID, at position: Vector3, halfExtent: Float = 0.5) -> SceneDistanceFieldInstance3D {
        SceneDistanceFieldInstance3D(
            id: OccluderPlacement3D.ID(entity: entity, part: 0, instance: nil),
            transform: Transform3D(translation: position),
            bounds: AABB(center: position, halfExtents: [halfExtent, halfExtent, halfExtent]),
            field: MeshDistanceFieldSlot3D(
                key: MeshDistanceFieldKey(high: 1, low: 1),
                dataOffset: 0,
                resolution: SIMD3<Int>(4, 4, 4),
                minimum: [-0.5, -0.5, -0.5],
                voxelSize: 0.25,
                range: 1
            )
        )
    }

    private func drain(
        _ field: inout SceneDistanceField3D, camera: Vector3, instances: [SceneDistanceFieldInstance3D]
    ) -> [SceneDistanceField3D.BrickUpdate] {
        var bricks: [SceneDistanceField3D.BrickUpdate] = []
        for _ in 0..<64 {
            let update = field.update(camera: camera, instances: instances)
            #expect(update.bricks.count <= 512)
            bricks += update.bricks
            if update.pendingBricks == 0 {
                break
            }
        }
        return bricks
    }

    /// Whether the brick overlaps the instance bounds widened by the four voxels a distance can reach.
    private func touches(_ brick: SceneDistanceField3D.BrickUpdate, _ instance: SceneDistanceFieldInstance3D) -> Bool {
        let voxel = Float(0.1) * Float(1 << brick.level)
        let size = voxel * 8
        let minimum = Vector3(Float(brick.coordinate.x), Float(brick.coordinate.y), Float(brick.coordinate.z)) * size
        let maximum = minimum + Vector3(size, size, size)
        let reach = Vector3(voxel * 4, voxel * 4, voxel * 4)
        let low = instance.bounds.min - reach, high = instance.bounds.max + reach
        return minimum.x <= high.x && maximum.x >= low.x && minimum.y <= high.y && maximum.y >= low.y
            && minimum.z <= high.z && maximum.z >= low.z
    }
}

@Suite("Global illumination status")
struct GlobalIlluminationStatus3DTests {
    @Test("A view that can run dynamic lighting has no fallback reason")
    func noReasonWhenEverythingIsAvailable() {
        #expect(GlobalIlluminationConditions3D(isSupportedPlatform: true).fallbackReason == nil)
    }

    @Test("Each missing condition is named")
    func missingConditionsAreNamed() {
        let reasons = [
            GlobalIlluminationConditions3D(usesPathTracing: true, isSupportedPlatform: true),
            GlobalIlluminationConditions3D(isSupportedPlatform: false),
            GlobalIlluminationConditions3D(isSupportedPlatform: true, supportsComputePasses: false),
            GlobalIlluminationConditions3D(isSupportedPlatform: true, filtersFloatTextures: false),
            GlobalIlluminationConditions3D(isSupportedPlatform: true, usesRasterizationRateMap: true)
        ].map(\.fallbackReason)
        #expect(reasons.allSatisfy { $0?.isEmpty == false })
        #expect(Set(reasons.compactMap { $0 }).count == reasons.count)
        #expect(reasons[0]?.contains("Path tracing") == true)
    }

    @Test("Desktop platforms are supported")
    func desktopPlatformsAreSupported() {
        #if os(macOS) || os(Windows) || os(Linux)
            #expect(GlobalIlluminationConditions3D.isPlatformSupported)
        #else
            #expect(!GlobalIlluminationConditions3D.isPlatformSupported)
        #endif
    }

    @Test("A view asks for dynamic lighting through its camera or through the project")
    func requestsFollowCameraAndProject() {
        func requests(_ camera: GlobalIlluminationMethod3D, project: GlobalIlluminationMethod3D, pathTracing: Bool = false) -> Bool {
            var environment = Environment3D()
            environment.globalIllumination = camera
            environment.pathTracing.isEnabled = pathTracing
            return environment.requestsDynamicGlobalIllumination(projectDefault: .init(method: project))
        }
        #expect(requests(.dynamic, project: .off))
        #expect(requests(.projectDefault, project: .dynamic))
        #expect(!requests(.off, project: .dynamic))
        #expect(!requests(.projectDefault, project: .off))
        // Path tracing stops the method from running, not the view from asking.
        #expect(requests(.dynamic, project: .off, pathTracing: true))
    }

    @Test("Statistics keep the snapshots of the listed views only")
    func statisticsKeepListedViews() {
        let statistics = Render3DGlobalIlluminationStatistics()
        statistics.record(.init(), view: 1)
        statistics.record(.init(), view: 2)
        statistics.retain([2])
        #expect(Array(statistics.snapshots.keys) == ["2"])
    }

    @Test("Status carries the fields of the surface cache and defaults to nothing")
    func statusHoldsSurfaceCacheFields() throws {
        let empty = Render3DGlobalIlluminationStatistics.Snapshot()
        #expect(empty.cachedVoxels == 0 && empty.contributingLights == 0 && empty.leftOutLights == 0)
        #expect(empty.bounces == 0 && empty.cacheMemoryBytes == 0 && empty.sunShadowed == 0)
        #expect(empty.suppressed.isEmpty && empty.leftOutReasons.isEmpty)
        var snapshot = empty
        snapshot.cachedVoxels = 512
        snapshot.contributingLights = 2
        snapshot.leftOutLights = 1
        snapshot.leftOutReasons = ["overBudget"]
        snapshot.bounces = 8
        snapshot.suppressed = ["screenSpaceGI", "dynamicIrradiance"]
        snapshot.cacheMemoryBytes = SurfaceCache3D.bytesPerView
        snapshot.sunShadowed = 1
        let decoded = try JSONDecoder().decode(Render3DGlobalIlluminationStatistics.Snapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot)
    }

    @Test("Dynamic lighting replaces screen-space GI and relit probes only while it runs")
    func dynamicLightingSuppressesOtherIndirectLight() {
        let statistics = Render3DGlobalIlluminationStatistics()
        let world = World()
        let view = world.spawn().id
        #expect(!statistics.replacesOtherIndirectLight(view: view), "A view without a snapshot keeps its methods.")
        var snapshot = Render3DGlobalIlluminationStatistics.Snapshot()
        snapshot.requested = .dynamic
        snapshot.active = .dynamic
        statistics.record(snapshot, view: view)
        #expect(statistics.replacesOtherIndirectLight(view: view))
        snapshot.active = .off
        snapshot.fallbackReason = "This device cannot run the compute passes of dynamic global illumination"
        statistics.record(snapshot, view: view)
        #expect(!statistics.replacesOtherIndirectLight(view: view), "A view that fell back keeps its own methods.")
        statistics.retain([])
        #expect(!statistics.replacesOtherIndirectLight(view: view))
    }

    @Test("A device that cannot run the cache passes falls back with the reason of compute passes")
    func deviceWithoutComputeFallsBack() {
        var conditions = GlobalIlluminationConditions3D()
        conditions.isSupportedPlatform = true
        conditions.supportsComputePasses = false
        #expect(conditions.fallbackReason?.contains("compute passes") == true)
    }

    @Test("A compute pass that could not be created falls back with the device's message")
    func failedPipelineFallsBack() {
        let failed = StubComputePipeline(failure: "Shader module rejected")
        let pending = StubComputePipeline(failure: nil)
        #expect(GlobalIlluminationConditions3D.creationFailure(of: [pending, nil]) == nil, "A pipeline that is still compiling is not a failure.")
        let failure = GlobalIlluminationConditions3D.creationFailure(of: [pending, nil, failed])
        #expect(failure == "Shader module rejected")
        var conditions = GlobalIlluminationConditions3D()
        conditions.isSupportedPlatform = true
        conditions.pipelineFailure = failure
        let reason = conditions.fallbackReason
        #expect(reason?.contains("Shader module rejected") == true)
        #expect(reason != GlobalIlluminationConditions3D(isSupportedPlatform: true, supportsComputePasses: false).fallbackReason)
    }
}

private final class StubComputePipeline: ComputePipelineState, @unchecked Sendable {
    let descriptor = ComputePipelineDescriptor(shader: Shader(source: "", entryPoint: "main", stage: .compute), debugName: "Stub")
    let creationFailure: String?
    var isReady: Bool { false }

    init(failure: String?) {
        self.creationFailure = failure
    }
}
