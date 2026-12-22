#if os(macOS) || os(Windows) || os(Linux)
import AdaAnimation
import AdaAssets
@testable import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaScene
import AdaTransform
import AdaUtils
import Foundation
import Math
import Testing

extension Render3DGPUTests {
    /// Specification 014: the screen probes of dynamic global illumination and the surfaces they are placed on.
    @MainActor
    @Suite("Dynamic global illumination screen probes", .enabled(if: GoldenFrame.isEnabled))
    struct ScreenProbes {
        typealias Room = DynamicGlobalIllumination.Room

        /// A half-resolution pixel of the prepass: the world position it stands for and the normal the trace uses.
        struct Sample {
            let position: Vector3
            let normal: Vector3
            let toCamera: Vector3
            /// The half-resolution pixel.
            let pixel: PointInt
        }

        @Test("The trace uses the interpolated normal of a coarse sphere, not its facets")
        func sphereNormalsMatchTheAnalyticNormal() async throws {
            let room = try await DynamicGlobalIllumination.room()
            let centre = Vector3(0, -0.2, 0.6)
            let radius: Float = 0.7
            // Twelve segments: each facet spans 30 degrees, so a normal rebuilt from depth is up to 15 degrees off.
            room.scene.app.main.spawn("Coarse sphere") {
                Mesh3DComponent(mesh: Mesh.generateSphere(radius: radius, segments: 12, rings: 8, renderDevice: room.scene.device), materials: [room.material])
                Transform(position: centre)
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()

            let samples = try await Self.samples(room)
            var errors: [Float] = []
            for sample in samples {
                let offset = sample.position - centre
                // On the sphere's facets, and facing the camera at less than 60 degrees: away from the silhouette.
                guard Swift.abs(offset.length - radius) < 0.08 * radius else {
                    continue
                }
                let analytic = offset.normalized
                guard analytic.dot(sample.toCamera) > 0.5 else {
                    continue
                }
                errors.append(Self.degrees(between: sample.normal, and: analytic))
            }
            #expect(errors.count > 200, "The sphere covers too few pixels: \(errors.count)")
            let worst = errors.max() ?? .infinity
            let mean = errors.reduce(0, +) / Float(max(errors.count, 1))
            #expect(worst < 2, "Largest angle to the analytic normal \(worst) degrees, mean \(mean), over \(errors.count) pixels")
        }

        @Test("The normals of a skinned mesh follow its pose")
        func skinnedNormalsFollowThePose() async throws {
            let room = try await DynamicGlobalIllumination.room()
            let size: Float = 1
            let centre = Vector3(0, -0.4, 0.8)
            let turn = Quat(axis: [0, 1, 0], angle: Float.pi * 35 / 180)
            let plain = Mesh.generateCube(size: [size, size, size], renderDevice: room.scene.device)
            let part = try #require(plain.models.first?.parts.first)
            var descriptor = part.meshDescriptor
            let count = descriptor.positions.elements.count
            descriptor[MeshDescriptor.jointIndices] = MeshBuffer(Array(repeating: Vector4.zero, count: count))
            descriptor[MeshDescriptor.jointWeights] = MeshBuffer(Array(repeating: Vector4(1, 0, 0, 0), count: count))
            let skinned = Mesh.generate(from: [descriptor], renderDevice: room.scene.device)
            let entity = room.scene.app.main.spawn("Turned by its skin") {
                Mesh3DComponent(mesh: skinned, materials: [room.material])
                Transform(position: centre)
            }
            let pose = Transform3D(quat: turn)
            let rig = try SkeletalRig(nodes: [
                .init(parentIndex: nil, restPose: SkeletalJointPose(), restMatrix: .identity),
                .init(parentIndex: nil, restPose: SkeletalJointPose(rotation: turn), restMatrix: pose),
            ])
            let player = try SkeletalAnimationPlayer(rig: rig, clips: [])
            let skin = GLTFImportResult.Skin(name: nil, joints: [1], skeletonRootIndex: nil, inverseBindMatrices: [.identity])
            var binding = SkinnedMesh3DComponent(modelRoot: entity.id, meshNodeIndex: 0, skin: skin)
            binding.updateMatrices(using: player)
            entity.components[SkinnedMesh3DComponent.self] = binding
            try room.setMethod(.dynamic)
            _ = try await room.settle()

            let inverse = pose.inverse
            var errors: [Float] = []
            for sample in try await Self.samples(room) {
                // The cube's own frame, in which its faces are axis-aligned.
                let local = inverse * Vector4(sample.position - centre, 0)
                let coordinates = [local.x, local.y, local.z]
                let magnitudes = coordinates.map { Swift.abs($0) }
                guard let axis = magnitudes.indices.max(by: { magnitudes[$0] < magnitudes[$1] }),
                    Swift.abs(magnitudes[axis] - size / 2) < 0.02,
                    // Away from the edges, where a pixel mixes two faces.
                    magnitudes.enumerated().allSatisfy({ $0.offset == axis || $0.element < size / 2 - 0.08 })
                else {
                    continue
                }
                let sign: Float = coordinates[axis] < 0 ? -1 : 1
                let face = Vector3(axis == 0 ? sign : 0, axis == 1 ? sign : 0, axis == 2 ? sign : 0)
                let expected = pose * Vector4(face, 0)
                errors.append(Self.degrees(between: sample.normal, and: Vector3(expected.x, expected.y, expected.z)))
            }
            #expect(errors.count > 200, "The cube covers too few pixels: \(errors.count)")
            let worst = errors.max() ?? .infinity
            #expect(worst < 2, "Largest angle to the posed face normal \(worst) degrees over \(errors.count) pixels")
        }

        // MARK: Indirect light follows surface detail (User Story 3)

        /// A room lit only by the sun through a strip left open along one wall: the sun lights a patch of the floor, and
        /// every other surface receives only the light that patch bounces. The sky is black.
        static func bounceRoom() async throws -> Room {
            let room = try await DynamicGlobalIllumination.room()
            let black = BakedLighting.texture(width: 2, height: 2) { _, _ in [0, 0, 0, 1] }
            try room.scene.configure {
                $0.imageBasedLighting = .init(asset: AssetHandle(ImageBasedLighting3D(irradiance: black, specular: black, brdf: black, specularLevels: 2)))
            }
            room.ceiling.components[Transform.self] = Transform(position: [1.5, 1.65, 0])
            var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
            light.intensity = 3
            light.castShadows = false
            room.scene.sun.components[DirectionalLightComponent.self] = light
            room.scene.sun.components[Transform.self] = Transform(rotation: Quat.euler([0.3, 1.55, 0]))
            return room
        }

        /// The indirect light debug view, decoded to linear light: the view stores `light / (1 + light)` in sRGB.
        static func indirectLight(_ room: Room, frames: Int = 30) async throws -> Image {
            try room.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
            defer { try? room.scene.configure { $0.globalIlluminationDebugView = .none } }
            return try await room.render(frames: frames)
        }

        static func decodedIndirect(_ image: Image, _ x: Int, _ y: Int) -> Float {
            let compressed = DynamicGlobalIllumination.light(image, (x, y))
            return compressed / max(1 - compressed, 1.0e-3)
        }

        @Test("SC-308: the indirect light of a sphere changes smoothly between neighbouring pixels")
        func sphereIndirectLightIsSmooth() async throws {
            let room = try await Self.bounceRoom()
            let centre = Vector3(0.3, -0.6, 0.6)
            let radius: Float = 0.6
            room.scene.app.main.spawn("Sphere") {
                Mesh3DComponent(mesh: Mesh.generateSphere(radius: radius, segments: 48, rings: 32, renderDevice: room.scene.device), materials: [room.material])
                Transform(position: centre)
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            let image = try await Self.indirectLight(room, frames: 60)
            try DynamicGlobalIllumination.save(image, "gi014-sphere-indirect")
            // The half-resolution pixels of the row through the sphere's centre that lie on the sphere.
            let samples = try await Self.samples(room)
            let onSphere = samples.filter { Swift.abs(($0.position - centre).length - radius) < 0.03 }
            let row = try #require(onSphere.min { Swift.abs($0.position.y - centre.y) < Swift.abs($1.position.y - centre.y) }).pixel.y
            let columns = onSphere.filter { $0.pixel.y == row }.map(\.pixel.x).sorted()
            let first = try #require(columns.first)
            let last = try #require(columns.last)
            #expect(last - first > 20, "The sphere spans too few pixels: \(columns)")
            // Silhouette pixels excluded; the debug view shows each half-resolution pixel as 2x2 pixels.
            let values = (first + 2...last - 2).map { Self.decodedIndirect(image, $0 * 2, row * 2) }
            let steps = zip(values, values.dropFirst()).map { Swift.abs($1 - $0) }
            let mean = values.reduce(0, +) / Float(values.count)
            #expect(mean > 0.02, "The sphere receives too little bounce to measure: \(mean)")
            #expect((steps.max() ?? 0) <= 0.02, "Largest step \(steps.max() ?? 0) along \(values)")
        }

        @Test("SC-307: a thin column in front of a brighter wall keeps its own light at its silhouette")
        func thinColumnDoesNotTakeTheWallsLight() async throws {
            let room = try await Self.bounceRoom()
            // A bright strip on the floor just in front of the far wall lights the wall; the column's face toward
            // the camera sees none of it.
            let glow = PBRMaterial()
            glow.baseColorFactor = .one
            glow.emissiveFactor = [4, 4, 4]
            room.scene.app.main.spawn("Glowing strip") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [4, 0.05, 0.3], renderDevice: room.scene.device), materials: [glow])
                Transform(position: [0, -1.45, 1.8])
            }
            room.scene.app.main.spawn("Column") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [0.16, 3, 0.16], renderDevice: room.scene.device), materials: [room.material])
                Transform(position: [0, 0, 0.4])
            }
            var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
            light.intensity = 0
            room.scene.sun.components[DirectionalLightComponent.self] = light
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            let image = try await Self.indirectLight(room, frames: 60)
            try DynamicGlobalIllumination.save(image, "gi014-thin-column")
            // The column's front face, found from the prepass, on a row in the lower half of the wall.
            let samples = try await Self.samples(room)
            let column = samples.filter { Swift.abs($0.position.z - 0.32) < 0.03 && Swift.abs($0.position.x) < 0.09 && Swift.abs($0.position.y + 0.6) < 0.05 }
            let row = try #require(column.first).pixel.y
            let xs = column.filter { $0.pixel.y == row }.map(\.pixel.x).sorted()
            let left = try #require(xs.first) * 2
            let right = (try #require(xs.last)) * 2 + 1
            let y = row * 2
            let centre = Self.decodedIndirect(image, (left + right) / 2, y)
            let wall = (Self.decodedIndirect(image, left - 12, y) + Self.decodedIndirect(image, right + 12, y)) / 2
            #expect(wall >= centre * 4, "The wall must be at least four times brighter: wall \(wall), column \(centre)")
            for x in [left, left + 1, right - 1, right] {
                let share = (Self.decodedIndirect(image, x, y) - centre) / max(wall - centre, 1.0e-4)
                #expect(share <= 0.1, "Pixel \(x) takes \(share) of the wall's light (wall \(wall), column \(centre))")
            }
        }

        @Test("US1.3: a wall lit only by the bounce of a coloured floor shows no patches of the cache's voxels")
        func colouredBounceShowsNoCachePatches() async throws {
            let room = try await Self.bounceRoom()
            let green = PBRMaterial()
            green.baseColorFactor = [0.2, 0.9, 0.2, 1]
            green.baseColorTexture = Texture2D(image: Image(width: 1, height: 1, color: .white))
            green.metallicFactor = 0
            green.roughnessFactor = 1
            room.floor.components[Mesh3DComponent.self] = Mesh3DComponent(
                mesh: Mesh.generateCube(size: [4.6, 0.3, 4.6], renderDevice: room.scene.device), materials: [green]
            )
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
            _ = try await room.render(frames: 60)
            // The mean of eight frames, so that what remains is the light's shape along the wall, not its noise.
            var frames: [Image] = []
            for _ in 0..<8 {
                frames.append(try await room.render(frames: 1))
            }
            try DynamicGlobalIllumination.save(frames[0], "gi014-coloured-bounce")
            for row in [140, 200, 260] {
                let values = (180...460).map { x in
                    frames.reduce(0) { $0 + Self.decodedIndirect($1, x, row) } / Float(frames.count)
                }
                let mean = values.reduce(0, +) / Float(values.count)
                #expect(mean > 0.02, "Row \(row) receives too little bounce to measure: \(mean)")
                // SC-305's limit for pixels four apart along a row.
                let step = DynamicGlobalIllumination.largestStep(values)
                #expect(step <= 0.02, "Row \(row): largest step \(step) at mean \(mean)")
            }
        }

        @Test("US3.2: the indirect light of a normal-mapped wall shows the bumps of the map")
        func normalMapShapesTheIndirectLight() async throws {
            func render(mapped: Bool) async throws -> (image: Image, room: Room) {
                let room = try await Self.bounceRoom()
                if mapped {
                    let material = PBRMaterial()
                    material.baseColorFactor = .one
                    material.baseColorTexture = Texture2D(image: Image(width: 1, height: 1, color: .white))
                    material.metallicFactor = 0
                    material.roughnessFactor = 1
                    // Eight horizontal stripes whose normals tilt alternately up and down by 40 degrees.
                    material.normalTexture = BakedLighting.texture(width: 4, height: 16) { _, y in
                        let tilt: Float = (y / 2) % 2 == 0 ? 0.64 : -0.64
                        return [0.5, 0.5 + tilt * 0.5, 0.5 + 0.77 * 0.5, 1]
                    }
                    room.farWall.components[Mesh3DComponent.self] = Mesh3DComponent(
                        mesh: Mesh.generateCube(size: [4.6, 3.6, 0.3], renderDevice: room.scene.device), materials: [material]
                    )
                }
                try room.setMethod(.dynamic)
                _ = try await room.settle()
                return (try await room.render(frames: 60), room)
            }
            let mapped = try await render(mapped: true)
            let plain = try await render(mapped: false)
            try DynamicGlobalIllumination.save(mapped.image, "gi014-normal-map")
            // The stripe of each row of the far wall in the middle of the image, from the wall's own height.
            let samples = try await Self.samples(mapped.room)
            var differences: [Float] = []
            var pattern: [Float] = []
            for sample in samples where sample.pixel.x == 160 && Swift.abs(sample.position.z - 2) < 0.02 && Swift.abs(sample.position.y) < 1.2 {
                let v = (sample.position.y + 1.8) / 3.6
                pattern.append(Int(Foundation.floor(v * 8)) % 2 == 0 ? 1 : -1)
                let x = sample.pixel.x * 2
                let y = sample.pixel.y * 2
                differences.append(DynamicGlobalIllumination.light(mapped.image, (x, y)) - DynamicGlobalIllumination.light(plain.image, (x, y)))
            }
            #expect(pattern.count > 40, "Too few wall rows: \(pattern.count)")
            let correlation = Self.correlation(differences, pattern)
            #expect(Swift.abs(correlation) > 0.5, "Correlation of the light with the stripes: \(correlation)")
        }

        @Test("FR-303: extra probes are placed where a tile's depth breaks")
        func extraProbesAtDepthBreaks() async throws {
            let room = try await DynamicGlobalIllumination.room()
            room.scene.app.main.spawn("Column") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [0.16, 3, 0.16], renderDevice: room.scene.device), materials: [room.material])
                Transform(position: [0, 0, 0.4])
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            let renderWorld = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
            let views = try #require(renderWorld.getResource(SkyVisibility3DViews.self))
            let downloaded = try await views.screenProbeCounters(view: room.scene.camera.id)
            let counters = try #require(downloaded, "The view has no probes")
            #expect(counters.validProbes > 0)
            #expect(counters.extraProbes > 0, "The column's silhouettes need extra probes: \(counters)")
        }

        @Test("A surface beyond the field's range keeps the light of the environment, as in Milestone 1")
        func beyondTheFieldKeepsTheEnvironment() async throws {
            let room = try await DynamicGlobalIllumination.room()
            // Move the room aside and look at a wall far beyond the field.
            for entity in room.shell {
                entity.components[Visibility.self] = .hidden
            }
            room.scene.app.main.spawn("Distant wall") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [400, 400, 1], renderDevice: room.scene.device), materials: [room.material])
                Transform(position: [0, 0, 150])
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
            let image = try await room.render(frames: 4)
            #expect(image.getPixel(x: 320, y: 240).green > 0.95, "A distant surface sees the whole sky")
        }

        static func correlation(_ a: [Float], _ b: [Float]) -> Float {
            let count = Float(a.count)
            let meanA = a.reduce(0, +) / count
            let meanB = b.reduce(0, +) / count
            var covariance: Float = 0
            var varianceA: Float = 0
            var varianceB: Float = 0
            for (x, y) in zip(a, b) {
                covariance += (x - meanA) * (y - meanB)
                varianceA += (x - meanA) * (x - meanA)
                varianceB += (y - meanB) * (y - meanB)
            }
            return covariance / max(Foundation.sqrt(varianceA * varianceB), 1.0e-12)
        }

        // MARK: Reading the surfaces

        /// Every half-resolution pixel of the prepass that holds a surface: its position from the camera ray and view
        /// depth, and the normal the trace uses.
        static func samples(_ room: Room) async throws -> [Sample] {
            let renderWorld = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
            let views = try #require(renderWorld.getResource(SkyVisibility3DViews.self))
            let normals = try #require(views.latestNormals(view: room.scene.camera.id), "The view has not been traced")
            let texels = try await Self.texels(of: normals, device: room.scene.device)
            let camera = try #require(room.scene.camera.components[Camera.self]).computedData
            let viewProjection = camera.projectionMatrix * camera.viewMatrix
            #expect(viewProjection != .identity, "The camera has no projection")
            let unproject = viewProjection.inverse
            let eye = camera.viewMatrix.inverse.origin
            func ray(_ ndc: Vector2) -> Vector3 {
                let point = unproject * Vector4(ndc.x, ndc.y, 0.5, 1)
                return (Vector3(point.x, point.y, point.z) / point.w - eye).normalized
            }
            let forward = ray(.zero)
            let width = normals.width
            let height = normals.height
            var samples: [Sample] = []
            samples.reserveCapacity(texels.count)
            for y in 0..<height {
                for x in 0..<width {
                    let texel = texels[y * width + x]
                    // z holds the view depth; 0 where nothing drew.
                    guard texel.z > 0 else {
                        continue
                    }
                    let direction = ray(Vector2((Float(x) + 0.5) / Float(width) * 2 - 1, 1 - (Float(y) + 0.5) / Float(height) * 2))
                    samples.append(Sample(
                        position: eye + direction * (texel.z / direction.dot(forward)),
                        normal: Self.decode(Vector2(texel.x, texel.y)),
                        toCamera: -direction,
                        pixel: PointInt(x: x, y: y)
                    ))
                }
            }
            return samples
        }

        /// The texels of an rgba16f texture, read through a compute pass because only 8-bit formats read back as images.
        static func texels(of texture: Texture2D, device: RenderDevice) async throws -> [Vector4] {
            let shader = Shader(
                source: """
                    @group(0) @binding(0) var image: texture_2d<f32>;
                    @group(0) @binding(1) var<storage, read_write> result: array<vec4f>;
                    @compute @workgroup_size(8, 8) fn readTexels(@builtin(global_invocation_id) id: vec3u) {
                        let size = textureDimensions(image);
                        if id.x >= size.x || id.y >= size.y {
                            return;
                        }
                        result[id.y * size.x + id.x] = textureLoad(image, vec2i(id.xy), 0);
                    }
                    """,
                entryPoint: "readTexels",
                stage: .compute
            )
            try shader.compile()
            let pipeline = try #require(device.createComputePipeline(from: .init(shader: shader, debugName: "Read texels")))
            for _ in 0..<500 where !pipeline.isReady {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(pipeline.isReady, "\(pipeline.creationFailure ?? "the readback pipeline is not ready")")
            let count = texture.width * texture.height
            let buffer = device.createBuffer(label: "Texel readback", length: count * 16, options: .storageShared)
            let command = device.createCommandQueue().makeCommandBuffer()
            let pass = try #require(command.beginComputePass(.init(label: "Read texels")))
            pass.setComputePipelineState(pipeline)
            pass.setResourceSet(.init(bindings: [
                .init(binding: 0, resource: .sampledTexture(texture, mipLevel: nil)),
                .init(binding: 1, resource: .buffer(buffer))
            ]), index: 0)
            pass.dispatch(threadgroups: SIMD3((texture.width + 7) / 8, (texture.height + 7) / 8, 1))
            pass.endComputePass()
            command.commit()
            let data = try await buffer.readData()
            return data.withUnsafeBytes { raw in
                (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 16, as: Vector4.self) }
            }
        }

        /// The inverse of the octahedral encoding of the trace shaders.
        static func decode(_ encoded: Vector2) -> Vector3 {
            var normal = Vector3(encoded.x, encoded.y, 1 - Swift.abs(encoded.x) - Swift.abs(encoded.y))
            if normal.z < 0 {
                normal.x = (1 - Swift.abs(encoded.y)) * (encoded.x >= 0 ? 1 : -1)
                normal.y = (1 - Swift.abs(encoded.x)) * (encoded.y >= 0 ? 1 : -1)
            }
            return normal.normalized
        }

        static func degrees(between first: Vector3, and second: Vector3) -> Float {
            Foundation.acos(Swift.min(1, Swift.max(-1, first.normalized.dot(second.normalized)))) * 180 / .pi
        }
    }
}
#endif
