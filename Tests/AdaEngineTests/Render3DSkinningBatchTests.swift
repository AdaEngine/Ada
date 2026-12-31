import AdaAnimation
import AdaAssets
import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaScene
import AdaTransform
import Foundation
import Math
import Testing

extension Render3DGPUTests {
    @Suite("Exact skinned instance batching")
    @MainActor
    struct SkinningBatches {
        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func smallModelNormalsMatchWorldSpaceGeometry() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            for sphere in scene.sphereEntities { sphere.components[Visibility.self] = .hidden }
            let material = PBRMaterial()
            let rotation = Quat.euler([0.3, 0.8, 0.1])
            let center = Vector3(0, 0.6, 0)
            let cube = scene.app.main.spawn("Rotated cube") {
                Mesh3DComponent(mesh: Mesh.generateCube(renderDevice: scene.device), materials: [material])
                Transform(rotation: rotation, position: center)
            }
            let reference = try await scene.render(.normals)
            // Convert units without changing any position, orientation or material in world space.
            let centimeters = Mesh.generateCube(size: [100, 100, 100], renderDevice: scene.device)
            cube.components[Mesh3DComponent.self] = Mesh3DComponent(mesh: centimeters, materials: [material])
            cube.components[Transform.self] = Transform(rotation: rotation, scale: [0.01, 0.01, 0.01], position: center)
            let scaled = try await scene.render(.normals)
            let tolerance = GoldenFrame.activeTolerance
            #expect(GoldenFrame.compare(scaled, reference, tolerance: tolerance).passes(tolerance),
                    "A small uniform scale suppressed normal rotation")
        }

        @Test
        func oldShadowSettingsDecodeWithoutChangingQuality() throws {
            let settings = try JSONDecoder().decode(
                ShadowSettings3D.self,
                from: Data(#"{"cascadeCount":3,"splitLambda":0.85}"#.utf8)
            )
            #expect(settings.resolution == 1024)
            #expect(settings.cascadeCount == 3 && settings.splitLambda == 0.85)
        }

        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func fourCascadeAtlasAndFarReceivers() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            var sun = try #require(scene.sun.components[DirectionalLightComponent.self])
            sun.shadowDistance = 8
            scene.sun.components[DirectionalLightComponent.self] = sun
            try scene.configure {
                $0.shadowCascadeCount = 4
                $0.shadows.resolution = 2048
                $0.shadows.splitLambda = 1
            }
            let image = try await scene.render(.cascades)
            let render = try #require(scene.app.getSubworldBuilder(by: .renderWorld))
            let shadow = try #require(render.getResource(DirectionalShadow3D.self))
            #expect(shadow.colorTexture?.size == SizeInt(width: 8192, height: 2048))
            #expect(shadow.colorTexture?.pixelFormat == .r32f, "Only one 32-bit depth channel is sampled")
            #expect(shadow.depthTexture?.size == SizeInt(width: 8192, height: 2048))
            #expect(shadow.cascadeSplits.w == 4 && abs(shadow.cascadeSplits.z - 8) < 0.001)
            let camera = try #require(scene.camera.components[Camera.self])
            let near = max(0.01, min(camera.projection.near, 100))
            #expect(abs(shadow.cascadeStarts.x - near) < 0.0001, "First blend interval ignores the fitted camera near plane")
            let ground = (260..<460).map { image.getPixel(x: 320, y: $0) }
            let cyan = ground.filter { $0.green > 0.3 && $0.green > $0.red * 1.7 && abs($0.blue - $0.green) < 0.08 }
            #expect(cyan.count > 5, "The fourth interval should cover a band of ground")
            let statistics = try #require(render.getResource(Render3DVisibilityStatistics.self))
            let key = "\(scene.camera.id):shadow3"
            #expect((statistics.snapshots[key]?.visibleMeshes ?? 0) > 0)
            let view = scene.camera.id
            let lastPasses = [3, 7, 206, 207]
            let previousLists = try #require(render.getResource(VisibleMesh3DLists.self))
            #expect(lastPasses.contains { !previousLists.items(view: view, pass: $0).isEmpty })
            try scene.configure { $0.shadows = ShadowSettings3D(cascadeCount: 3, resolution: 512) }
            _ = try await scene.render(.none)
            let smaller = try #require(render.getResource(DirectionalShadow3D.self))
            #expect(smaller.colorTexture?.size == SizeInt(width: 1536, height: 512))
            #expect(smaller.colorTexture?.pixelFormat == .r32f, "Only one 32-bit depth channel is sampled")
            #expect(smaller.cascadeSplits.w == 3)
            #expect(statistics.snapshots[key]?.visibleMeshes == 0)
            let lists = try #require(render.getResource(VisibleMesh3DLists.self))
            for pass in lastPasses {
                let released = lists.items(view: view, pass: pass).isEmpty
                #expect(released, "A removed cascade retained its draw list")
                #expect(lists.count(view: view, pass: pass).visibleMeshes == 0)
            }
            try scene.configure { $0.shadows.isEnabled = false }
            _ = try await scene.render(.none)
            let disabled = try #require(render.getResource(VisibleMesh3DLists.self))
            for pass in Array(0...7) + Array(200...207) {
                let released = disabled.items(view: view, pass: pass).isEmpty
                #expect(released, "Disabled shadows retained a draw list")
            }
            #expect(!disabled.items(view: view, pass: -1).isEmpty)
        }

        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func shadowAtlasTracksResolutionAndCascadeCount() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            try scene.configure { $0.shadows = ShadowSettings3D(cascadeCount: 3, resolution: 2048) }
            _ = try await scene.render(.none)
            let render = try #require(scene.app.getSubworldBuilder(by: .renderWorld))
            let shadow = try #require(render.getResource(DirectionalShadow3D.self))
            #expect(shadow.colorTexture?.size == SizeInt(width: 6144, height: 2048))
            try scene.configure { $0.shadows = ShadowSettings3D(cascadeCount: 1, resolution: 1024) }
            _ = try await scene.render(.none)
            #expect(render.getResource(DirectionalShadow3D.self)?.colorTexture?.size == SizeInt(width: 1024, height: 1024))
        }

        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func packedBuffersKeepExactPosesHistoryAndOverflow() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            var uniforms = Skinning3DUniforms()
            let a = scene.app.main.spawn().id, b = scene.app.main.spawn().id, overflow = scene.app.main.spawn().id
            let first = [Transform3D](repeating: Transform3D(translation: [1, 2, 3]), count: Skinning3DUniforms.maximumJoints / 2)
            let second = [Transform3D](repeating: Transform3D(translation: [-3, 4, 5]), count: Skinning3DUniforms.maximumJoints / 2)
            uniforms.beginFrame(device: scene.device)
            let leftValue = uniforms.writePacked(first, for: a, device: scene.device, revision: nil)

            let left = try #require(leftValue)
            let rightValue = uniforms.writePacked(second, for: b, device: scene.device, revision: nil)

            let right = try #require(rightValue)
            let otherValue = uniforms.writePacked([.identity], for: overflow, device: scene.device, revision: nil)

            let other = try #require(otherValue)
            uniforms.finishPackedWrites()
            #expect(ObjectIdentifier(left) == ObjectIdentifier(right))
            #expect(ObjectIdentifier(left) != ObjectIdentifier(other))
            #expect(uniforms.packedOffset(for: a) == 0 && uniforms.packedOffset(for: b) == Skinning3DUniforms.maximumJoints / 2)
            #expect(Self.matrices(try await left.readData()) == first + second)
            uniforms.beginFrame(device: scene.device)
            _ = uniforms.writePacked(first, for: b, device: scene.device, revision: nil)
            let changedValue = uniforms.writePacked(second, for: a, device: scene.device, revision: nil)

            let changed = try #require(changedValue)
            uniforms.finishPackedWrites()
            #expect(uniforms.packedOffset(for: b) == 0 && uniforms.packedOffset(for: a) == Skinning3DUniforms.maximumJoints / 2)
            #expect(Self.matrices(try await changed.readData()) == first + second)
            let previous = try #require(uniforms.previousBuffer(for: a))
            #expect(Self.matrices(try await previous.readData()) == second + first)
            // A material can leave a packed batch (for example, atmosphere mode).
            // Its individual upload must not overwrite the other instance's page.
            let sharedBytes = try await changed.readData()
            let separate = uniforms.write(first, for: a, device: scene.device)
            let separateBuffer = try #require(separate)
            #expect(ObjectIdentifier(separateBuffer) != ObjectIdentifier(changed))
            #expect(uniforms.packedOffset(for: a) == 0)
            #expect(try await changed.readData() == sharedBytes)
        }

        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func batchedSkinPosesMatchStaticGeometryAndShadows() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            for sphere in scene.sphereEntities { sphere.components[Visibility.self] = .hidden }
            let plain = Mesh.generateCube(renderDevice: scene.device)
            let part = try #require(plain.models.first?.parts.first)
            var descriptor = part.meshDescriptor
            let count = descriptor.positions.elements.count
            descriptor[MeshDescriptor.jointIndices] = MeshBuffer(Array(repeating: Vector4.zero, count: count))
            descriptor[MeshDescriptor.jointWeights] = MeshBuffer(Array(repeating: Vector4(1, 0, 0, 0), count: count))
            let skinned = Mesh.generate(from: [descriptor], renderDevice: scene.device)
            let material = PBRMaterial()
            material.baseColorFactor = [0.65, 0.3, 0.2, 1]
            let shifts: [Vector3] = [[0.2, 0, 0], [-0.2, 0.25, 0]]
            var entities: [Entity] = []
            for index in shifts.indices {
                let entity = scene.app.main.spawn("Independent pose") {
                    Mesh3DComponent(mesh: skinned, materials: [material])
                    Transform(position: [index == 0 ? -0.7 : 0.7, 0.6, 0])
                }
                let rig = try SkeletalRig(nodes: [
                    .init(parentIndex: nil, restPose: SkeletalJointPose(), restMatrix: .identity),
                    .init(parentIndex: nil, restPose: SkeletalJointPose(translation: shifts[index]), restMatrix: Transform3D(translation: shifts[index])),
                ])
                let player = try SkeletalAnimationPlayer(rig: rig, clips: [])
                let skin = GLTFImportResult.Skin(name: nil, joints: [1], skeletonRootIndex: nil, inverseBindMatrices: [.identity])
                var binding = SkinnedMesh3DComponent(modelRoot: entity.id, meshNodeIndex: 0, skin: skin)
                binding.updateMatrices(using: player)
                entity.components[SkinnedMesh3DComponent.self] = binding
                entities.append(entity)
            }
            let batch = try await scene.render(.none)
            let renderWorld = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            let sources = try #require(renderWorld.getResource(ExtractedMesh3DSources.self)).meshes.filter { entities.map(\.id).contains($0.entity) }
            #expect(sources.count == 2 && sources.map(\.skinningOffset).sorted() == [0, 1])
            for (index, entity) in entities.enumerated() {
                entity.components[SkinnedMesh3DComponent.self] = nil
                var mesh = try #require(entity.components[Mesh3DComponent.self]); mesh.mesh = plain
                entity.components[Mesh3DComponent.self] = mesh
                var pose = try #require(entity.components[Transform.self]); pose.position += shifts[index]
                entity.components[Transform.self] = pose
            }
            let reference = try await scene.render(.none)
            #expect(GoldenFrame.compare(batch, reference, tolerance: GoldenFrame.activeTolerance).passes(GoldenFrame.activeTolerance),
                    "Packing independent poses must preserve both visible geometry and cast shadows.")
        }

        @Test(.enabled(if: Render3DDebugViewGPUTests.enabled))
        func stablePackedLayoutReusesHistoryAndRepackingPreservesPoses() async throws {
            let scene = try await Render3DDebugViewGPUTests.makeScene()
            let a = scene.app.main.spawn().id
            let b = scene.app.main.spawn().id
            let id = UUID()
            var uniforms = Skinning3DUniforms()
            var last: (any UniformBuffer)?
            let flight = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
            var recent: [ObjectIdentifier] = []
            for frame in 0 ..< flight + 3 {
                uniforms.beginFrame(device: scene.device)
                let pose = Transform3D(translation: [Float(frame), 1, 0])
                let revision = SkinningPoseRevision(id: id, generation: UInt64(frame))
                let value = uniforms.writePacked([pose], for: a, device: scene.device, revision: revision)
                let current = try #require(value)
                _ = uniforms.writePacked([.identity], for: b, device: scene.device, revision: nil)
                uniforms.finishPackedWrites()
                let previous = try #require(uniforms.previousBuffer(for: b))
                if let last {
                    #expect(previous === last, "Stable pages should use the existing GPU palette for motion")
                    let history = Self.matrices(try await previous.readData())
                    #expect(history[0] == Transform3D(translation: [Float(frame - 1), 1, 0]))
                }
                #expect(!recent.suffix(flight).contains(ObjectIdentifier(current)))
                recent.append(ObjectIdentifier(current))
                last = current
            }

            // Only the second slot changes skeleton identity. Both instances
            // still draw together and must see one remapped history page.
            uniforms.beginFrame(device: scene.device)
            let revision = SkinningPoseRevision(id: id, generation: UInt64(flight + 3))
            _ = uniforms.writePacked([.identity], for: a, device: scene.device, revision: revision)
            let replacement = Transform3D(translation: [8, 2, 1])
            _ = uniforms.writePacked(
                [replacement],
                for: b,
                device: scene.device,
                revision: SkinningPoseRevision(id: UUID(), generation: 1)
            )
            uniforms.finishPackedWrites()
            let remapped = try #require(uniforms.previousBuffer(for: a))
            #expect(remapped === uniforms.previousBuffer(for: b))
            let history = Self.matrices(try await remapped.readData())
            #expect(history[0] == Transform3D(translation: [Float(flight + 2), 1, 0]))
            #expect(history[1] == replacement)
        }

        private static func matrices(_ data: Data) -> [Transform3D] {
            data.withUnsafeBytes { bytes in
                (0 ..< data.count / MemoryLayout<Transform3D>.stride).map {
                    bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Transform3D>.stride, as: Transform3D.self)
                }
            }
        }
    }
}
