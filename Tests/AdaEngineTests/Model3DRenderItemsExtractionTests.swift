import AdaAnimation
import AdaEngine
@testable import AdaScene
#if DEBUG
import Synchronization
#endif
@_spi(Internal) @testable import AdaApp
@_spi(Internal) @testable import AdaRender
import Testing

@MainActor
@Suite("Model3D render item extraction")
struct Model3DRenderItemsExtractionTests {
    #if DEBUG && canImport(Dispatch) && !os(WASI)
    @Test("Colocated palettes keep per-owner poses and ordered changes without intermediate snapshots")
    func independentSkinRowsMatchOwners() async throws {
        try Self.setupHeadlessRenderEngineIfNeeded()
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(Model3DPlugin())
        try await app.build()
        let pose = SkeletalJointPose()
        let rig = try SkeletalRig(nodes: [
            .init(parentIndex: nil, restPose: pose, restMatrix: .identity),
            .init(parentIndex: 0, restPose: pose, restMatrix: .identity)
        ])
        let track = try SkeletalAnimationTrack(
            nodeIndex: 1,
            path: .translation,
            interpolation: .linear,
            times: [0, 1],
            values: [.zero, [1, 0, 0, 0]]
        )
        let skin = GLTFImportResult.Skin(name: nil, joints: [1], skeletonRootIndex: nil, inverseBindMatrices: [.identity])
        var roots: [Entity] = []
        for i in 0..<137 {
            var player = try SkeletalAnimationPlayer(rig: rig, clips: [.init(name: "Run", tracks: [track])])
            try player.play("Run", transitionDuration: 0, startTime: Double(i) / 100)
            let root = app.main.spawn { Transform() }
            root.components[ModelAnimation3DComponent.self] = ModelAnimation3DComponent(player: player)
            root.components[SkinnedMesh3DComponent.self] = SkinnedMesh3DComponent(modelRoot: root.id, meshNodeIndex: 0, skin: skin)
            roots.append(root)
        }
        // Removing the last consumer leaves an empty matching archetype in the world.
        let joint = app.main.spawn { Transform() }
        joint.components[ModelNode3DComponent.self] = ModelNode3DComponent(modelRoot: roots[0].id, nodeIndex: 1)
        await app.main.runScheduler(.preUpdate, deltaTime: 0)
        await app.main.runScheduler(.postUpdate, deltaTime: 0)
        joint.components.remove(ModelNode3DComponent.self)
        await app.main.runScheduler(.preUpdate, deltaTime: 0)
        let journal = app.main.componentChanges
        let cursor = journal.observe([SkinnedMesh3DComponent.identifier])
        final class Counter: Sendable { let value = Atomic<Int>(0) }
        let snapshots = Counter()
        await SkeletalAnimation3DSystem.poseSnapshotObserver.withValue({
            _ = snapshots.value.wrappingAdd(1, ordering: .relaxed)
        }) {
            await app.main.runScheduler(.postUpdate, deltaTime: 0.125)
        }
        #expect(snapshots.value.load(ordering: .relaxed) == 0, "Copied poses without a node consumer")
        let changes = try #require(journal.read(after: cursor).changes)
        #expect(changes.map(\.entity) == roots.map(\.id))
        for (i, root) in roots.enumerated() {
            let player = try #require(root.components[ModelAnimation3DComponent.self]).player
            let palette = try #require(root.components[SkinnedMesh3DComponent.self])
            #expect(player.time == Double(i) / 100 + 0.125)
            #expect(palette.matrices == [player.globalTransforms[1]])
        }
        // A single skin owned by another root must invalidate the join before any clock advances.
        roots[0].components[SkinnedMesh3DComponent.self] = SkinnedMesh3DComponent(
            modelRoot: roots[1].id, meshNodeIndex: 0, skin: skin
        )
        await app.main.runScheduler(.postUpdate, deltaTime: 0.125)
        let owner = try #require(roots[1].components[ModelAnimation3DComponent.self]).player
        #expect(abs(owner.time - 0.26) < 1e-10)
        #expect(roots[0].components[SkinnedMesh3DComponent.self]?.matrices == [owner.globalTransforms[1]])
        let frozen = try #require(roots[2].components[SkinnedMesh3DComponent.self])
        roots[2].components[ModelAnimation3DComponent.self]?.player.isPlaying = false
        await app.main.runScheduler(.postUpdate, deltaTime: 0.125)
        #expect(roots[2].components[SkinnedMesh3DComponent.self]?.poseGeneration == frozen.poseGeneration)
    }
    #endif

    @Test("hierarchy visibility updates after ancestor edits and reparenting")
    func hierarchyVisibilityUpdatesAcrossExtractions() async throws {
        try Self.setupHeadlessRenderEngineIfNeeded()
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin()).addPlugin(RenderWorldPlugin()).addPlugin(Model3DPlugin())
        try await app.build()
        let hidden = app.main.spawn { Transform(); Visibility.hidden }
        let branch = app.main.spawn { Transform() }
        hidden.addChild(branch)
        let mesh = Self.makeTriangleMesh(), material = PBRMaterial()
        var children: [Entity] = []
        for _ in 0..<12 {
            let child = app.main.spawn { Mesh3DComponent(mesh: mesh, materials: [material]); Transform() }
            branch.addChild(child)
            children.append(child)
        }
        let initial = try await VisibleMesh3D.capture(from: app)
        #expect(initial.count.visibleMeshes == 0)
        hidden.components.remove(Visibility.self)
        let revealed = try await VisibleMesh3D.capture(from: app)
        #expect(revealed.count.visibleMeshes == 12)
        hidden.components[Visibility.self] = .hidden
        children[0].removeFromParent()
        let reparented = try await VisibleMesh3D.capture(from: app)
        #expect(reparented.items.first?.entity == children[0].id)
        #expect(reparented.count.visibleMeshes == 1)
    }

    @Test("extracted meshes become one instanced opaque 3D item and lighting is extracted")
    func extractedMeshesBecomeInstancedItems() async throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let app = AppWorlds(main: World())
        app
            .addPlugin(MainSchedulerPlugin())
            .addPlugin(TransformPlugin())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(Model3DPlugin())

        try await app.build()

        let mesh = Self.makeTriangleMesh()
        let material = PBRMaterial()
        material.baseColorFactor = [0.2, 0.4, 0.6, 1]
        material.metallicFactor = 0.75
        material.roughnessFactor = 0.25
        let meshEntity = app.main.spawn("Cube 1") {
            Mesh3DComponent(mesh: mesh, materials: [material])
            Transform(position: [1, 2, 3])
        }
        app.main.spawn("Cube 2") {
            Mesh3DComponent(mesh: mesh, materials: [material])
            Transform(position: [4, 5, 6])
        }
        app.main.spawn("Key Light") {
            DirectionalLightComponent(
                radiance: [1, 0.8, 0.6],
                intensity: 2.5,
                castShadows: true,
                shadowDistance: 42,
                shadowBias: 0.001,
                shadowSlopeBias: 0.004
            )
            Transform()
        }

        await app.main.runScheduler(.preUpdate)

        let renderWorld = try #require(app.getSubworldBuilder(by: .renderWorld)?.main)
        renderWorld.insertResource(MainWorld(world: app.main))
        await renderWorld.runScheduler(.extract)

        let sources = try #require(renderWorld.getResource(ExtractedMesh3DSources.self)).meshes
        #expect(sources.count == 2)
        let visible = try VisibleMesh3D.capture(from: renderWorld)
        #expect(visible.items.count == 1)
        #expect(visible.items.first?.entity == meshEntity.id)
        #expect(visible.items.first?.batchRange == 0..<2)
        #expect(material.baseColorFactor == [0.2, 0.4, 0.6, 1])
        #expect(material.metallicFactor == 0.75)
        #expect(material.roughnessFactor == 0.25)

        let extractedLighting = try #require(renderWorld.getResource(ExtractedLighting3D.self))
        let directionalLight = try #require(extractedLighting.directionalLight)
        #expect(directionalLight.directionToLight == [0, 0, -1])
        #expect(directionalLight.radiance == [1, 0.8, 0.6])
        #expect(directionalLight.intensity == 2.5)
        #expect(directionalLight.castsShadows)
        #expect(directionalLight.shadowDistance == 42)
        #expect(directionalLight.shadowBias == 0.001)
        #expect(directionalLight.shadowSlopeBias == 0.004)

        // The extraction is repeatable: a second pass sees the same meshes.
        await renderWorld.runScheduler(.extract)
        #expect(try #require(renderWorld.getResource(ExtractedMesh3DSources.self)).meshes.count == 2)
    }

    @Test("mesh shadow flags split batches and survive extraction")
    func meshShadowFlagsSplitBatchesAndSurviveExtraction() async throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let app = AppWorlds(main: World())
        app
            .addPlugin(MainSchedulerPlugin())
            .addPlugin(TransformPlugin())
            .addPlugin(RenderWorldPlugin())
            .addPlugin(Model3DPlugin())

        try await app.build()

        let mesh = Self.makeTriangleMesh()
        let material = PBRMaterial()
        let caster = app.main.spawn("Caster") {
            Mesh3DComponent(mesh: mesh, materials: [material])
            Transform()
        }
        let satellite = app.main.spawn("Satellite") {
            Mesh3DComponent(
                mesh: mesh,
                materials: [material],
                castShadows: false,
                receiveShadows: false
            )
            Transform(position: [1, 0, 0])
        }

        await app.main.runScheduler(.preUpdate)

        let renderWorld = try #require(app.getSubworldBuilder(by: .renderWorld)?.main)
        renderWorld.insertResource(MainWorld(world: app.main))
        await renderWorld.runScheduler(.extract)

        let visible = try VisibleMesh3D.capture(from: renderWorld)
        #expect(visible.items.count == 2)

        let casterItem = try #require(visible.items.first { $0.entity == caster.id })
        #expect(casterItem.castShadows)
        #expect(casterItem.receiveShadows)
        #expect(casterItem.batchRange == 0..<1)

        let satelliteItem = try #require(visible.items.first { $0.entity == satellite.id })
        #expect(!satelliteItem.castShadows)
        #expect(!satelliteItem.receiveShadows)
        #expect(satelliteItem.batchRange == 1..<2)
    }

    private static func setupHeadlessRenderEngineIfNeeded() throws {
        guard unsafe RenderEngine.shared == nil else {
            return
        }

        unsafe RenderEngine.configurations.preferredBackend = .headless
        try RenderEngine.setupRenderEngine()
    }

    private static func makeTriangleMesh() -> Mesh {
        let device = unsafe RenderEngine.shared.renderDevice
        var descriptor = MeshDescriptor(name: "Triangle")
        descriptor.positions = MeshBuffer([
            Vector3(0, 0.5, 0),
            Vector3(-0.5, -0.5, 0),
            Vector3(0.5, -0.5, 0)
        ])
        descriptor.normals = MeshBuffer([
            Vector3(0, 0, 1),
            Vector3(0, 0, 1),
            Vector3(0, 0, 1)
        ])
        descriptor.indicies = [0, 1, 2]
        return Mesh.generate(from: [descriptor], renderDevice: device)
    }
}

@Suite("Directional shadow 3D math")
struct DirectionalShadow3DMathTests {
    @Test("shadow projection centers the camera coverage volume")
    func shadowProjectionCentersCameraCoverageVolume() {
        let cameraWorld = Transform3D(translation: [0, 0, -10])
        let distance: Float = 30
        let center = Vector3(0, 0, -10) + Vector3(0, 0, 1) * (distance * 0.5)
        let viewProjection = DirectionalShadow3DMath.makeViewProjection(
            cameraViewMatrix: cameraWorld.inverse,
            directionToLight: Vector3(0.5, 1, -0.5).normalized,
            shadowDistance: distance
        )

        let projectedCenter = viewProjection * Vector4(center, 1)
        let normalizedTexelSize = 2 / Float(DirectionalShadow3D.resolution)
        #expect(Swift.abs(projectedCenter.x) <= normalizedTexelSize * 0.5)
        #expect(Swift.abs(projectedCenter.y) <= normalizedTexelSize * 0.5)
        #expect(projectedCenter.z > 0)
        #expect(projectedCenter.z < projectedCenter.w)
    }

    @Test("sub-texel camera movement keeps the shadow projection stable")
    func subTexelCameraMovementKeepsShadowProjectionStable() {
        let distance: Float = 30
        let resolution = DirectionalShadow3D.resolution
        let worldUnitsPerTexel = distance / Float(resolution)
        let directionToLight = Vector3(0, 1, -1).normalized
        let firstCameraWorld = Transform3D(translation: [0, 0, -10])
        let secondCameraWorld = Transform3D(
            translation: [worldUnitsPerTexel * 0.2, 0, -10]
        )

        let firstProjection = DirectionalShadow3DMath.makeViewProjection(
            cameraViewMatrix: firstCameraWorld.inverse,
            directionToLight: directionToLight,
            shadowDistance: distance,
            shadowMapResolution: resolution
        )
        let secondProjection = DirectionalShadow3DMath.makeViewProjection(
            cameraViewMatrix: secondCameraWorld.inverse,
            directionToLight: directionToLight,
            shadowDistance: distance,
            shadowMapResolution: resolution
        )

        #expect(firstProjection == secondProjection)
    }
}
