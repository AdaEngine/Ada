@_spi(Internal) import AdaApp
import AdaECS
import AdaPhysics
@_spi(Internal) @testable import AdaRender
import AdaScene
import AdaTransform
import Math
import Testing

@MainActor
@Suite(.serialized)
struct SceneMeshAuthoringRuntimeTests {
    @Test("A static GLB-style ramp preserves its hole and follows its parent in native physics")
    func publishesExactTriangleCollision() async throws {
        let app = try await makeApp()
        let model = try makeRamp()
        let instancePose = Transform(rotation: .init(axis: .up, angle: .pi / 2), position: [6, 1, 4])
        let instance = app.main.spawn("Room Instance") { instancePose }
        let reference = Model3DSource(source: "Ramp.glb", staticCollision: .meshTriangles)
        let owner = app.main.spawn("Ramp") {
            Transform(position: [1, 2, 0])
            reference
        }
        instance.addChild(owner)
        try reference.instantiate(model, in: app.main, under: owner)
        let modelLocal = try #require(owner.components[SceneMeshCollisionGeometry.self]?.surface)
        #expect(modelLocal.indices.count == 12)

        await app.main.runScheduler(.physicsSync)
        let physics = try #require(app.main.physicsWorld3D)
        let matrix = instancePose.matrix * Transform3D(translation: [1, 2, 0])
        let hit = try #require(verticalCast(x: -1, matrix: matrix, in: physics))
        #expect(abs(hit.position.y - 3.3) < 0.001)
        #expect(verticalCast(x: 0, matrix: matrix, in: physics) == nil)
        let initialCollider = try #require(owner.components[SceneMeshCollisionStatus.self]?.colliderEntityID)

        owner.components[Transform.self]?.scale = .zero
        await app.main.runScheduler(.physicsSync)
        #expect(owner.components[SceneMeshCollisionStatus.self]?.isStale == true)
        #expect(verticalCast(x: -1, matrix: matrix, in: physics)?.entityID == initialCollider)

        owner.components[Transform.self]?.scale = .one
        let moved = Transform(rotation: instancePose.rotation, position: [9, 1, 4])
        instance.components[Transform.self] = moved
        await app.main.runScheduler(.physicsSync)
        #expect(verticalCast(x: -1, matrix: matrix, in: physics) == nil)
        let movedMatrix = moved.matrix * Transform3D(translation: [1, 2, 0])
        #expect(verticalCast(x: -1, matrix: movedMatrix, in: physics) != nil)
        #expect(owner.components[SceneMeshCollisionStatus.self]?.error == nil)

        instance.isActive = false
        await app.main.runScheduler(.physicsSync)
        #expect(verticalCast(x: -1, matrix: movedMatrix, in: physics) == nil)
        instance.isActive = true
        await app.main.runScheduler(.physicsSync)
        #expect(verticalCast(x: -1, matrix: movedMatrix, in: physics) != nil)

        owner.components[Model3DSource.self] = nil
        await app.main.runScheduler(.physicsSync)
        #expect(verticalCast(x: -1, matrix: movedMatrix, in: physics) == nil)
    }

    @Test("One thousand decorative placements share the model's render batch")
    func sharesImportedModelGeometry() async throws {
        let app = try await makeApp()
        let model = try makeRamp()
        let placements = (0..<1_000).map { index in
            SceneMeshPlacement(id: UInt64(index + 1), transform: .init(position: [Float(index), 0, 0]))
        }
        let reference = Model3DSource(source: "Ramp.glb", meshPlacements: placements)
        let owner = app.main.spawn("Ramp Decorations") { Transform(); reference }
        let root = try reference.instantiate(model, in: app.main, under: owner)
        #expect(owner.children.count == 1)
        #expect(root.children.count == 1)
        let part = try #require(root.children.first)
        let batch = try #require(part.components[Mesh3DInstancesComponent.self])
        #expect(batch.instances.map(\.id) == placements.map(\.id))
        #expect(batch.instances.last?.transform.origin == Vector3(999, 0.5, 0))
        #expect(owner.components[SceneMeshCollisionGeometry.self] == nil)
    }

    @Test("Invalid collision settings preserve the model and report the collider error")
    func keepsModelVisibleWhenCollisionCannotBuild() async throws {
        let app = try await makeApp()
        let model = try makeRamp()
        let reference = Model3DSource(source: "Ramp.glb", staticCollision: .box, collisionBoxSize: [0, 1, 1])
        let owner = app.main.spawn("Ramp") { Transform(); reference }
        let root = try reference.instantiate(model, in: app.main, under: owner)
        let state = try #require(owner.components[Model3DSourceState.self])
        #expect(state.rootEntityID == root.id)
        #expect(state.supportsStaticMeshCollision)
        #expect(state.error?.contains("dimensions") == true)
        #expect(owner.components[SceneMeshCollisionGeometry.self] == nil)
    }

    @Test("Collision follows the actual rendered transform of a matrix-authored GLB node")
    func matchesRenderedMatrixNode() async throws {
        let app = try await makeApp()
        let model = try makeRamp(nodeMatrix: .init(translation: [0, 0.5, 0], rotation: .identity, scale: [-1, 1, 1]))
        let reference = Model3DSource(source: "Ramp.glb", staticCollision: .meshTriangles)
        let owner = app.main.spawn("Ramp") { Transform(); reference }
        let root = try reference.instantiate(model, in: app.main, under: owner)
        let renderedNode = try #require(root.children.first?.children.first)
        let matrix = try #require(renderedNode.components[Transform.self]?.matrix)
        let expected = (matrix * Vector4(-1, -0.2, 0, 1)).xyz
        await app.main.runScheduler(.physicsSync)
        let physics = try #require(app.main.physicsWorld3D)
        let actual = try #require(verticalCast(x: -1, matrix: matrix, in: physics))
        #expect((actual.position - expected).length < 0.001)
    }

    private func makeApp() async throws -> AppWorlds {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let app = AppWorlds(main: World())
        app.addPlugin(MainSchedulerPlugin()).addPlugin(TransformPlugin()).addPlugin(Physics3DPlugin(gravity: .zero)).addPlugin(Model3DPlugin())
        try await app.build()
        return app
    }

    private func makeRamp(nodeMatrix: Transform3D = .init(translation: [0, 0.5, 0])) throws -> ModelAsset3D {
        let device = try #require(unsafe RenderEngine.shared?.renderDevice)
        var descriptor = MeshDescriptor(name: "Ramp with hole")
        descriptor.positions = MeshBuffer([
            Vector3(-2, -0.4, -1), [-2, -0.4, 1], [-0.5, -0.1, 1], [-0.5, -0.1, -1],
            [0.5, 0.1, -1], [0.5, 0.1, 1], [2, 0.4, 1], [2, 0.4, -1]
        ])
        descriptor.indicies = [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7]
        let mesh = Mesh.generate(from: [descriptor], renderDevice: device)
        return ModelAsset3D(
            nodes: [
                .init(name: "Ramp Group", transform: .identity, meshIndex: nil, children: [1]),
                .init(name: "Ramp", transform: nodeMatrix, meshIndex: 0, children: []),
            ],
            meshes: [mesh],
            materials: [PBRMaterial()],
            scenes: [[0]],
            defaultScene: 0
        )
    }

    private func verticalCast(x: Float, matrix: Transform3D, in physics: PhysicsWorld3D) -> Raycast3DHit? {
        physics.raycast(from: (matrix * Vector4(x, 4, 0, 1)).xyz, to: (matrix * Vector4(x, -4, 0, 1)).xyz)
    }
}
