@_spi(Internal) import AdaApp
@testable import AdaCorePipelines
import AdaEngine
@_spi(Internal) @testable import AdaRender
@testable import AdaScene
import Testing

@MainActor
@Suite("Incremental mesh extraction")
struct Model3DIncrementalExtractionTests {
    @Test("Moving rigid batches preserve ordered draw data until culling changes")
    func rigidMotion() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), paint = PBRMaterial(), other = PBRMaterial()
        other.baseColorFactor = [1, 0, 0, 1]
        let entities = (0..<6).map { i in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [i.isMultiple(of: 2) ? paint : other])
                GlobalTransform(matrix: .identity)
            }
        }
        let view = app.main.spawn().id
        let device = unsafe RenderEngine.shared.renderDevice
        let projection = Transform3D.orthographic(left: -10, right: 10, top: 10, bottom: -10, zNear: 0.1, zFar: 100)
        var lists = VisibleMesh3DLists(), materials = PBR3DUniforms()
        func frame(_ step: Float, hidden: Int) async throws {
            for (index, entity) in entities.enumerated() {
                let position = Vector3(index == hidden ? 100 : Float(index), step, 5)
                entity.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: position))
            }
            await render.runScheduler(.extract)
            let candidates = try #require(render.getResource(ExtractedMesh3DSources.self))
            materials.beginFrame()
            lists.prepareMain(
                sources: candidates,
                view: view,
                viewMatrix: .identity,
                projection: projection,
                cullingProjection: projection,
                settings: MeshVisibilitySettings3D(),
                device: device,
                materials: &materials
            )
            var reference = VisibleMesh3DLists(), comparison = PBR3DUniforms()
            comparison.beginFrame()
            reference.prepare(
                sources: candidates.meshes,
                view: view,
                pass: -1,
                viewMatrix: .identity,
                projection: projection,
                cullingProjection: projection,
                settings: MeshVisibilitySettings3D(),
                device: device,
                materials: &comparison
            )
            let tested = lists.items(view: view, pass: -1), expected = reference.items(view: view, pass: -1)
            #expect(tested.map(\.worldTransform) == expected.map(\.worldTransform))
            #expect(tested.map(\.entity) == expected.map(\.entity))
            #expect(tested.map(\.batchRange) == expected.map(\.batchRange))
            #expect(materials.buffer(for: paint) != nil && materials.buffer(for: other) != nil)
            let count = lists.count(view: view, pass: -1)
            #expect(count.visibleMeshes == 5 && count.frustumRejected == 1 && count.drawCalls == 2)
            let result = try #require(lists.buffers(view: view, pass: -1).instances?.buffer)
            let normal = try #require(reference.buffers(view: view, pass: -1).instances?.buffer)
            for i in 0..<5 {
                let offset = i * MemoryLayout<Flat3DInstanceData>.stride
                let actual = unsafe result.contents().load(fromByteOffset: offset, as: Flat3DInstanceData.self)
                let baseline = unsafe normal.contents().load(fromByteOffset: offset, as: Flat3DInstanceData.self)
                #expect(actual == baseline)
            }
        }
        try await frame(0, hidden: 2)
        try await frame(1, hidden: 2)
        let warm = lists.preparedPassCount
        for i in 2...6 { try await frame(Float(i), hidden: 2) }
        #expect(lists.preparedPassCount == warm, "Rigid motion resolved unchanged batches")
        // The visible count stays constant, but different sources need new slots.
        try await frame(7, hidden: 0)
        #expect(lists.preparedPassCount == warm + 1)
    }

    @Test("Static placements reuse the visible batch until a placement or parent moves")
    func staticPlacements() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let first = Mesh3DInstance(id: 1, transform: Transform3D(translation: [-1, 0, 0]))
        let second = Mesh3DInstance(id: 2, transform: Transform3D(translation: [1, 0, 0]))
        let parent = app.main.spawn {
            Mesh3DInstancesComponent(mesh: mesh, materials: [material], instances: [first, second])
            GlobalTransform(matrix: Transform3D(translation: [0, 0, 5]))
        }
        let ordinary = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: Transform3D(translation: [0, 2, 5]))
        }
        let device = unsafe RenderEngine.shared.renderDevice
        let view = app.main.spawn().id
        let projection = Transform3D.orthographic(left: -10, right: 10, top: 10, bottom: -10, zNear: 0.1, zFar: 100)
        var lists = VisibleMesh3DLists(), materials = PBR3DUniforms()
        func frame() async throws -> Int {
            await render.runScheduler(.extract)
            materials.beginFrame()
            lists.prepareMain(
                sources: try #require(render.getResource(ExtractedMesh3DSources.self)),
                view: view,
                viewMatrix: .identity,
                projection: projection,
                cullingProjection: projection,
                settings: MeshVisibilitySettings3D(),
                device: device,
                materials: &materials
            )
            return lists.count(view: view, pass: -1).visibleMeshes
        }

        _ = try await frame()
        let visible = try await frame()
        #expect(visible == 3)
        let warm = lists.preparedPassCount
        let buffer = try #require(lists.buffers(view: view, pass: -1).instances?.buffer)
        _ = try await frame()
        #expect(lists.preparedPassCount == warm, "Static placements rebuilt their draw list")
        #expect(lists.buffers(view: view, pass: -1).instances?.buffer === buffer)

        // The camera skips both the edit and the frame that settles the previous placements.
        let moved = Mesh3DInstance(id: 2, transform: Transform3D(translation: [50, 0, 0]))
        parent.components[Mesh3DInstancesComponent.self] = Mesh3DInstancesComponent(
            mesh: mesh, materials: [material], instances: [first, moved]
        )
        await render.runScheduler(.extract)
        await render.runScheduler(.extract)
        let afterEdit = try await frame()
        #expect(afterEdit == 2)
        #expect(lists.preparedPassCount > warm)
        ordinary.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [40, 0, 5]))
        let afterMotion = try await frame()
        #expect(afterMotion == 1)
        parent.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [30, 0, 5]))
        let afterParent = try await frame()
        #expect(afterParent == 0)
    }

    @Test("An unchanged main pass reuses batches, including after skipping a camera frame")
    func stableVisibility() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let entity = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: Transform3D(translation: [0, 0, 5]))
        }
        let device = unsafe RenderEngine.shared.renderDevice
        let view = app.main.spawn().id
        let projection = Transform3D.orthographic(left: -10, right: 10, top: 10, bottom: -10, zNear: 0.1, zFar: 100)
        var lists = VisibleMesh3DLists(), materials = PBR3DUniforms()
        var camera = Transform3D.identity, settings = MeshVisibilitySettings3D()
        func prepare(_ candidates: ExtractedMesh3DSources) {
            materials.beginFrame()
            lists.prepareMain(
                sources: candidates,
                view: view,
                viewMatrix: camera,
                projection: projection,
                cullingProjection: projection * camera,
                settings: settings,
                device: device,
                materials: &materials
            )
        }
        func frame() async throws {
            await render.runScheduler(.extract)
            prepare(try #require(render.getResource(ExtractedMesh3DSources.self)))
        }
        try await frame()
        try await frame()
        let count = lists.preparedPassCount
        let buffer = try #require(lists.buffers(view: view, pass: -1).instances?.buffer)
        try await frame()
        #expect(lists.preparedPassCount == count, "An unchanged camera rebuilt static batches")
        #expect(lists.buffers(view: view, pass: -1).instances?.buffer === buffer)
        #expect(materials.buffer(for: material) != nil)
        #expect(lists.count(view: view, pass: -1).visibleMeshes == 1)

        // A camera may miss both the move and the frame that settles the motion vector.
        entity.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [2, 0, 5]))
        await render.runScheduler(.extract)
        await render.runScheduler(.extract)
        try await frame()
        #expect(lists.preparedPassCount == count + 1)
        #expect(lists.items(view: view, pass: -1).first?.worldTransform.origin.x == 2)
        material.baseColorFactor = [1, 0, 0, 1]
        try await frame()
        let colored = try #require(lists.buffers(view: view, pass: -1).instances?.buffer)
        let value = unsafe colored.contents().load(as: Flat3DInstanceData.self)
        #expect(value.color == material.baseColorFactor)
        try await frame()
        camera = Transform3D(translation: [50, 0, 0])
        try await frame()
        #expect(lists.count(view: view, pass: -1).visibleMeshes == 0)
        settings.frustumCulling = false
        try await frame()
        #expect(lists.count(view: view, pass: -1).visibleMeshes == 1)
        var candidates = try #require(render.getResource(ExtractedMesh3DSources.self))
        // A live material may change between extraction and a render pass.
        let retained = try #require(candidates.meshes.first?.materials.first as? PBRMaterial)
        retained.baseColorFactor = [0, 1, 0, 1]
        prepare(candidates)
        let edited = try #require(lists.buffers(view: view, pass: -1).instances?.buffer)
        let next = unsafe edited.contents().load(as: Flat3DInstanceData.self)
        #expect(next.color == retained.baseColorFactor)
        candidates.meshes[0].transform = Transform3D(translation: [3, 0, 5])
        prepare(candidates)
        #expect(lists.items(view: view, pass: -1).first?.worldTransform.origin.x == 3)
        entity.components[Visibility.self] = .hidden
        try await frame()
        #expect(lists.items(view: view, pass: -1).isEmpty)
    }

    @Test("Dense transform rows keep source order when another component moves a chunk row")
    func denseRemap() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let entities = (0..<192).map { _ in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [material])
                GlobalTransform(matrix: .identity)
            }
        }
        await render.runScheduler(.extract)
        let ids = try sources(render).map(\.entity)
        app.main.insert(Transform(), for: entities[2].id)
        for entity in entities {
            let position = Vector3(Float(entity.id), 1, 0)
            app.main.insert(GlobalTransform(matrix: Transform3D(translation: position)), for: entity.id)
        }
        await render.runScheduler(.extract)
        let moved = try #require(render.getResource(ExtractedMesh3DSources.self))
        let expected = Array(ids.indices)
        #expect(moved.transformChanges == expected)
        #expect(moved.meshes.map(\.entity) == ids)
        #expect(moved.meshes.allSatisfy { $0.transform.origin.x == Float($0.entity) })
        await render.runScheduler(.extract)
        let stopped = try #require(render.getResource(ExtractedMesh3DSources.self))
        #expect(stopped.transformChanges == expected)
        #expect(stopped.meshes.allSatisfy { $0.transform == $0.previousTransform })
        await render.runScheduler(.extract)
        #expect(render.getResource(ExtractedMesh3DSources.self)?.transformChanges?.isEmpty == true)
    }

    @Test("Dense transform history preserves stable source indices and motion through a stop")
    func denseTransforms() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), paint = PBRMaterial()
        let entities = (0..<3).map { _ in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [paint])
                GlobalTransform(matrix: .identity)
            }
        }
        func frame() async throws -> ExtractedMesh3DSources {
            await render.runScheduler(.extract)
            return try #require(render.getResource(ExtractedMesh3DSources.self))
        }
        let original = try await frame()
        let slot = try #require(original.meshes.firstIndex { $0.entity == entities[1].id })
        func moveManyTimes() {
            for x in 0..<32_769 {
                app.main.insert(GlobalTransform(matrix: Transform3D(translation: [Float(x), 2, 0])), for: entities[1].id)
            }
        }
        moveManyTimes()
        let moved = try await frame()
        #expect(moved.transformChanges == [slot], "Dense transform history forced full reconciliation")
        #expect(moved.meshes[slot].previousTransform == .identity)
        #expect(moved.meshes[slot].transform.origin == Vector3(32_768, 2, 0))
        #expect(moved.meshes[slot].bounds?.center == mesh.bounds.center + Vector3(32_768, 2, 0))
        #expect(original.meshes[slot].transform == .identity)
        let stopped = try await frame()
        #expect(stopped.transformChanges == [slot])
        #expect(stopped.meshes[slot].previousTransform == moved.meshes[slot].transform)
        let settled = try await frame()
        #expect(settled.transformChanges?.isEmpty == true)

        // The visibility edit is older than all the individual records still in the ring.
        entities[2].components[Visibility.self] = .hidden
        moveManyTimes()
        let hidden = try await frame()
        #expect(hidden.transformChanges == nil)
        #expect(hidden.meshes.count == 2)
        #expect(!hidden.meshes.contains { $0.entity == entities[2].id })
    }

    @Test("Pose changes preserve immutable geometry, refresh bounds and fall back on membership edits")
    func skinnedPoseReusesGeometry() async throws {
        let (app, render) = try await makeApp()
        let plain = cube()
        var descriptor = try #require(plain.models.first?.parts.first?.meshDescriptor)
        let count = descriptor.positions.elements.count
        descriptor[MeshDescriptor.jointIndices] = MeshBuffer(Array(repeating: Vector4.zero, count: count))
        descriptor[MeshDescriptor.jointWeights] = MeshBuffer(Array(repeating: Vector4(1, 0, 0, 0), count: count))
        let mesh = Mesh.generate(from: [descriptor], renderDevice: unsafe RenderEngine.shared.renderDevice)
        let material = PBRMaterial()
        let animated = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material])
            GlobalTransform(matrix: .identity)
        }
        let other = app.main.spawn {
            Mesh3DComponent(mesh: plain, materials: [material])
            GlobalTransform(matrix: .identity)
        }
        let skin = GLTFImportResult.Skin(name: nil, joints: [1], skeletonRootIndex: nil, inverseBindMatrices: [.identity])
        var binding = SkinnedMesh3DComponent(modelRoot: animated.id, meshNodeIndex: 0, skin: skin)
        let rig = try SkeletalRig(nodes: [
            .init(parentIndex: nil, restPose: nil, restMatrix: .identity),
            .init(parentIndex: nil, restPose: nil, restMatrix: Transform3D(translation: [2, 0, 0]))
        ])
        let player = try SkeletalAnimationPlayer(rig: rig, clips: [])
        animated.components[SkinnedMesh3DComponent.self] = binding
        await render.runScheduler(.extract)
        let builds = try #require(render.getResource(Model3DExtractionCache.self)).geometryBuildCount
        binding.updateMatrices(using: player)
        animated.components[SkinnedMesh3DComponent.self] = binding
        animated.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [1, 0, 0]))
        other.components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [-1, 0, 0]))
        await render.runScheduler(.extract)
        let moved = try sources(render)
        let extracted = try #require(moved.first { $0.entity == animated.id })
        #expect(extracted.previousTransform.origin.x == 0 && extracted.transform.origin.x == 1)
        #expect(extracted.skinningBuffer != nil)
        #expect(try #require(extracted.bounds).min.x == 2.5)
        #expect(moved.first { $0.entity == other.id }?.transform.origin.x == -1)
        let updated = try #require(render.getResource(Model3DExtractionCache.self)).geometryBuildCount
        #expect(updated == builds, "A new pose rebuilt unchanged mesh geometry")
        await render.runScheduler(.extract)
        #expect(try sources(render).first { $0.entity == animated.id }?.previousTransform.origin.x == 1)
        // A forest with 2,000 rigs publishes more global transforms than the
        // journal can retain. Poses still read every current transform directly.
        func updateManyTransforms() {
            for x in 0..<32_769 {
                app.main.insert(GlobalTransform(matrix: Transform3D(translation: [Float(x), 0, 0])), for: other.id)
            }
        }
        updateManyTransforms()
        await render.runScheduler(.extract)
        let retained = try #require(render.getResource(Model3DExtractionCache.self)).geometryBuildCount
        #expect(retained == builds, "Transform overflow rebuilt unchanged skinned geometry")
        #expect(try sources(render).first { $0.entity == other.id }?.transform.origin.x == 32_768)

        // A membership edit may already have left the ring when extraction runs.
        animated.components[SkinnedMesh3DComponent.self] = nil
        updateManyTransforms()
        await render.runScheduler(.extract)
        let unskinned = try #require(try sources(render).first { $0.entity == animated.id })
        #expect(unskinned.skinningBuffer == nil)
        #expect(try #require(unskinned.bounds).min.x == 0.5)
        other.components[Visibility.self] = .hidden
        await render.runScheduler(.extract)
        #expect(try sources(render).map(\.entity) == [animated.id])
    }

    @Test("Render nodes release geometry snapshots so moving one mesh keeps the source buffer")
    func renderNodesDoNotRetainSourceArray() async throws {
        let (app, render) = try await makeApp(core3D: true)
        let mesh = cube(), material = PBRMaterial()
        let entities = (0..<128).map { _ in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity)
            }
        }
        await render.runScheduler(.extract)
        let main = Main3DRenderNode(), directional = DirectionalShadow3DRenderNode(), local = LocalShadow3DRenderNode()
        main.update(from: render)
        directional.update(from: render)
        local.update(from: render)
        func address() throws -> UInt {
            try sources(render).withUnsafeBufferPointer { UInt(bitPattern: try #require($0.baseAddress)) }
        }
        let original = try address()
        entities[0].components[GlobalTransform.self] = GlobalTransform(matrix: Transform3D(translation: [10, 0, 0]))
        await render.runScheduler(.extract)
        #expect(try address() == original)
        #expect(try sources(render).first?.transform.origin.x == 10)
        // Keep all three nodes alive across extraction, like the real render graph.
        withExtendedLifetime((main, directional, local)) {}
    }

    @Test("Camera-only frames retain geometry and its array; moving objects settle their motion history")
    func cameraFramesAndMotionHistory() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube()
        let material = PBRMaterial()
        let entities = (0..<128).map { index in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: Transform3D(translation: [Float(index), 0, 3]))
            }
        }
        let camera = app.main.spawn {
            Camera(); Transform()
        }
        await render.runScheduler(.extract)
        let initial = try sources(render)
        let builds = render.getResource(Model3DExtractionCache.self)?.geometryBuildCount
        for index in 0..<16 {
            camera.components[Transform.self] = Transform(position: [Float(index), 3, -6])
            await render.runScheduler(.extract)
        }
        let retained = try sources(render)
        #expect(builds == 128)
        #expect(render.getResource(Model3DExtractionCache.self)?.geometryBuildCount == builds)
        initial.withUnsafeBufferPointer { first in
            retained.withUnsafeBufferPointer { second in #expect(first.baseAddress == second.baseAddress) }
        }
        let old = try #require(initial.first { $0.entity == entities[0].id })
        let moved = Transform3D(translation: [12, 4, 8])
        entities[0].components[GlobalTransform.self] = GlobalTransform(matrix: moved)
        await render.runScheduler(.extract)
        let moving = try #require(try sources(render).first { $0.entity == entities[0].id })
        #expect(moving.transform == moved && moving.previousTransform == old.transform)
        #expect(moving.bounds?.center == mesh.bounds.center + moved.origin)
        #expect(initial.first?.transform == old.transform)
        await render.runScheduler(.extract)
        let stopped = try #require(try sources(render).first { $0.entity == entities[0].id })
        #expect(stopped.previousTransform == stopped.transform)
        #expect(render.getResource(Model3DExtractionCache.self)?.geometryBuildCount == builds)
    }

    @Test("In-tick component and mutable-query edits refresh geometry, bindings, LOD and culling")
    func sourceAndLODEdits() async throws {
        let (app, render) = try await makeApp()
        let red = PBRMaterial(), green = PBRMaterial()
        let mesh = cube(), wider = cube(size: [4, 4, 4])
        let entity = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [red]); GlobalTransform(matrix: .identity)
        }
        await render.runScheduler(.extract)
        let tick = app.main.currentTick
        let edit = Query<Ref<Mesh3DComponent>>(from: app.main)
        edit.forEach { component in
            component.wrappedValue.mesh = wider
            component.wrappedValue.materials[0] = green
            component.wrappedValue.castShadows = false
            component.wrappedValue.receiveShadows = false
        }
        entity.components[MeshLOD3DComponent.self] = MeshLOD3DComponent(alternatives: [mesh], screenThresholds: [0.2], maximumDistance: 50)
        entity.components[NoFrustumCulling.self] = NoFrustumCulling()
        await render.runScheduler(.extract)
        let changed = try #require(try sources(render).first)
        #expect(app.main.currentTick == tick)
        #expect(changed.mesh.bounds == wider.bounds && changed.materials.first === green)
        #expect(!changed.castShadows && !changed.receiveShadows && changed.forceVisible)
        #expect(changed.alternatives.count == 1 && changed.thresholds == [0.2] && changed.maximumDistance == 50)
        Query<Ref<MeshLOD3DComponent>>(from: app.main).forEach { lod in
            lod.wrappedValue.alternatives.append(wider)
            lod.wrappedValue.screenThresholds = [0.3, 0.1]
            lod.wrappedValue.fadeDistance = 7
        }
        await render.runScheduler(.extract)
        let levels = try #require(try sources(render).first)
        #expect(levels.alternatives.count == 2 && levels.thresholds == [0.3, 0.1] && levels.fadeDistance == 7)
        // Material objects stay live even when their owning component is unchanged.
        green.baseColorFactor = [0.1, 0.8, 0.3, 1]
        entity.components.remove(MeshLOD3DComponent.self)
        entity.components.remove(NoFrustumCulling.self)
        await render.runScheduler(.extract)
        let removed = try #require(try sources(render).first)
        #expect(removed.alternatives.isEmpty && removed.maximumDistance == nil && !removed.forceVisible)
        #expect((removed.materials.first as? PBRMaterial)?.baseColorFactor == green.baseColorFactor)
    }

    @Test("Hidden, removed and newly spawned meshes compact without stale slots")
    func membershipChanges() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let entities = (0..<12).map { _ in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity)
            }
        }
        await render.runScheduler(.extract)
        entities[2].components[Visibility.self] = .hidden
        entities[7].components.remove(Mesh3DComponent.self)
        await render.runScheduler(.extract)
        #expect(Set(try sources(render).map(\.entity)) == Set(entities.enumerated().filter { $0.offset != 2 && $0.offset != 7 }.map { $0.element.id }))
        entities[2].components.remove(Visibility.self)
        let extra = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: Transform3D(translation: [50, 0, 0]))
        }
        await render.runScheduler(.extract)
        let result = try sources(render)
        #expect(result.count == 12 && Set(result.map(\.entity)).count == 12)
        #expect(result.first { $0.entity == extra.id }?.transform.origin.x == 50)
        for entity in entities { entity.components.remove(Mesh3DComponent.self) }
        extra.components.remove(Mesh3DComponent.self)
        await render.runScheduler(.extract)
        #expect(try sources(render).isEmpty)
    }

    private func cube(size: Vector3 = .one) -> Mesh {
        Mesh.generateCube(size: size, renderDevice: unsafe RenderEngine.shared.renderDevice)
    }

    @Test("Shared material tables keep newly assigned and hidden animated graphs live, and release removed bindings")
    func sharedMaterialClocks() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let entities = (0..<24).map { _ in
            app.main.spawn {
                Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity)
            }
        }
        await render.runScheduler(.extract)
        let graph = ShaderGraph(
            target: .pbrSurface,
            output: "output",
            nodes: [
                .init(id: "time", operation: .time), .init(id: "output", operation: .output, inputs: ["roughness": .init("time")]),
            ]
        )
        let animated = try ShaderGraphMaterial(source: .init(graph: graph))
        material.graphMaterial = animated
        var clock = ShaderGraphClock()
        clock.advance(delta: 1)
        render.insertResource(clock)
        await render.runScheduler(.extract)
        #expect(animated.valueRevision > 0)
        let firstRevision = animated.valueRevision
        for entity in entities { entity.components[Visibility.self] = .hidden }
        clock.advance(delta: 1)
        render.insertResource(clock)
        await render.runScheduler(.extract)
        #expect(try sources(render).isEmpty)
        #expect(animated.valueRevision > firstRevision)
        animated.setTime(3)
        let manual = animated.valueRevision
        clock.advance(delta: 1)
        render.insertResource(clock)
        await render.runScheduler(.extract)
        #expect(animated.valueRevision == manual)
        for entity in entities { entity.components.remove(Mesh3DComponent.self) }
        material.graphMaterial = try ShaderGraphMaterial(source: .init(graph: graph))
        let unbound = try #require(material.graphMaterial)
        clock.advance(delta: 1)
        render.insertResource(clock)
        await render.runScheduler(.extract)
        #expect(unbound.valueRevision == 0)
    }

    @Test("Replacing the main world cannot reuse slots for colliding numeric entity IDs")
    func replacementWorld() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let first = app.main.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity)
        }
        await render.runScheduler(.extract)
        #expect(try sources(render).count == 1)
        let replacement = World()
        render.insertResource(MainWorld(world: replacement))
        await render.runScheduler(.extract)
        #expect(try sources(render).isEmpty)
        let next = replacement.spawn {
            Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: Transform3D(translation: [15, 0, 0]))
        }
        #expect(first.id == next.id)
        await render.runScheduler(.extract)
        #expect(try sources(render).first?.transform.origin.x == 15)
    }

    @Test("Path-tracing roles split raster meshes from tracer-only proxies, inherited from ancestors")
    func pathTracingRolesSplitSources() async throws {
        let (app, render) = try await makeApp()
        let mesh = cube(), material = PBRMaterial()
        let detailed = app.main.spawn { Transform(); PathTracingGeometry3D.rasterOnly }
        let proxyRoot = app.main.spawn { Transform(); PathTracingGeometry3D.pathTracingOnly }
        let plain = app.main.spawn { Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity) }
        let child = app.main.spawn { Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity) }
        let proxy = app.main.spawn { Mesh3DComponent(mesh: mesh, materials: [material]); GlobalTransform(matrix: .identity) }
        detailed.addChild(child)
        proxyRoot.addChild(proxy)
        await render.runScheduler(.extract)
        let extracted = try #require(render.getResource(ExtractedMesh3DSources.self))
        // Raster passes see the plain and the raster-only mesh, never the proxy.
        #expect(Set(extracted.meshes.map(\.entity)) == [plain.id, child.id])
        #expect(extracted.pathTracingProxies.map(\.entity) == [proxy.id])
        // The tracer sees the plain mesh and the proxy, never the raster-only detail.
        #expect(Set(extracted.pathTracedMeshes.map(\.entity)) == [plain.id, proxy.id])

        // Removing the role rebuilds the cached source and returns the proxy to raster.
        proxyRoot.components.remove(PathTracingGeometry3D.self)
        await render.runScheduler(.extract)
        let restored = try #require(render.getResource(ExtractedMesh3DSources.self))
        #expect(Set(restored.meshes.map(\.entity)) == [plain.id, child.id, proxy.id])
        #expect(restored.pathTracingProxies.isEmpty)
    }

    @Test("Without path-tracing roles the published raster list is the tracer's list")
    func withoutRolesTracerSeesRasterList() async throws {
        let (app, render) = try await makeApp()
        _ = app.main.spawn { Mesh3DComponent(mesh: cube(), materials: [PBRMaterial()]); GlobalTransform(matrix: .identity) }
        await render.runScheduler(.extract)
        let extracted = try #require(render.getResource(ExtractedMesh3DSources.self))
        #expect(extracted.pathTracingProxies.isEmpty)
        #expect(extracted.pathTracedMeshes.map(\.entity) == extracted.meshes.map(\.entity))
    }

    private func makeApp(core3D: Bool = false) async throws -> (AppWorlds, World) {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(Model3DPlugin())
        if core3D { app.addPlugin(CameraPlugin()).addPlugin(Core3DPlugin()) }
        try await app.build()
        let render = try #require(app.getSubworldBuilder(by: .renderWorld)?.main)
        render.insertResource(MainWorld(world: app.main))
        return (app, render)
    }

    private func sources(_ world: World) throws -> [Mesh3DRenderSource] {
        try #require(world.getResource(ExtractedMesh3DSources.self)).meshes
    }
}
