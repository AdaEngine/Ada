#if os(macOS) || os(Windows) || os(Linux)
import AdaAssets
@testable import AdaCorePipelines
import AdaECS
@_spi(Internal) @testable import AdaRender
@testable import AdaScene
import AdaTransform
import AdaUtils
import Foundation
import Math
import Testing

@Suite("Path tracing settings and BVH")
struct Render3DPathTracingSettingsTests {
    @Test func oldScenesStayOptedOutAndSettingsRoundTrip() throws {
        #expect(try JSONDecoder().decode(Environment3D.self,from:Data("{}".utf8)).pathTracing.isEnabled == false)
        var environment = Environment3D()
        environment.pathTracing = .init(isEnabled:true,samplesPerPixel:4,maximumBounces:6,resolutionScale:0.75,historyLimit:64)
        environment.pathTracing.textureTileSize = 512
        #expect(try JSONDecoder().decode(Environment3D.self,from:JSONEncoder().encode(environment)).pathTracing == environment.pathTracing)
        #expect(try JSONDecoder().decode(PathTracing3D.self,from:Data("{\"isEnabled\":true}".utf8)).maximumBounces == 3)
        var invalid = PathTracing3D(isEnabled:true,samplesPerPixel:0,maximumBounces:100,resolutionScale:.nan,historyLimit:-1)
        invalid.rayBias = .infinity; invalid.maximumDistance = -.infinity
        #expect(invalid.sanitized.samplesPerPixel == 1 && invalid.sanitized.maximumBounces == 8)
        #expect(invalid.sanitized.resolutionScale == 0.5 && invalid.sanitized.historyLimit == 1)
        #expect(invalid.sanitized.rayBias.isFinite && invalid.sanitized.maximumDistance.isFinite)
        invalid.textureTileSize = -1
        #expect(invalid.sanitized.textureTileSize == 128)
        invalid.textureTileSize = 100000
        #expect(invalid.sanitized.textureTileSize == 512)
    }

    @Test func denoiserSettingsDefaultRoundTripAndSanitize() throws {
        let decoded = try JSONDecoder().decode(PathTracing3D.self,from:Data("{\"isEnabled\":true}".utf8))
        #expect(decoded.denoiser == .automatic && decoded.minimumHistoryWeight == 1.0 / 32)
        var settings = PathTracing3D(isEnabled:true)
        settings.denoiser = .rayReconstruction
        settings.minimumHistoryWeight = 0.25
        #expect(try JSONDecoder().decode(PathTracing3D.self,from:JSONEncoder().encode(settings)) == settings)
        settings.minimumHistoryWeight = .nan
        #expect(settings.sanitized.minimumHistoryWeight == 1.0 / 32)
        settings.minimumHistoryWeight = 0
        #expect(settings.sanitized.minimumHistoryWeight == 0.005)
    }

    @Test func transportDecodesOldAndOptInSettings() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(PathTracing3D.self, from: Data(#"{"isEnabled":true}"#.utf8))
        let interactive = try decoder.decode(
            PathTracing3D.self,
            from: Data(#"{"isEnabled":true,"transport":"interactive","radianceCache":false}"#.utf8)
        )
        let encoder = JSONEncoder()
        let oldJSON = try #require(JSONSerialization.jsonObject(with: encoder.encode(old)) as? [String: Any])
        let interactiveJSON = try #require(JSONSerialization.jsonObject(with: encoder.encode(interactive)) as? [String: Any])
        #expect(oldJSON["transport"] as? String == "exhaustive")
        #expect(interactiveJSON["transport"] as? String == "interactive")
        #expect(interactiveJSON["radianceCache"] as? Bool == false)
        #expect(interactive != old)
    }

    @Test func emissiveTrianglePackingKeepsSourceIdentityAcrossReordering() {
        let vertices: [Vector4] = [Vector4(0, 0, 0, 0), Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0)]
            + Array(repeating: .zero, count: 9)
        func table(for instances: [UInt64]) -> PathTracing3DEmitterTable {
            var table = PathTracing3DEmitterTable()
            for identifier in instances {
                table.append(
                    vertices,
                    first: 0,
                    transform: .identity,
                    material: Int(identifier),
                    maximumDistance: 0,
                    identity: .init(entity: 42, instance: identifier, part: 0, triangle: 3)
                )
            }
            table.finish()
            return table
        }
        let ordered = table(for: [1, 3])
        let reordered = table(for: [3, 1])
        let expanded = table(for: [2, 3, 1])
        #expect(reordered.identities == ordered.identities)
        #expect(reordered.words == ordered.words)
        #expect(reordered.identityDigest.value == ordered.identityDigest.value)
        #expect(expanded.identities.filter { $0.instance != 2 } == ordered.identities)
        #expect(expanded.identityDigest.value != ordered.identityDigest.value)
        #expect(reordered.words[0].w == 1 && reordered.words[6].w == 3)
    }

    @Test func pathTracingSurfaceVariantNeedsBothOutputs() {
        // Without both outputs attached the variant would write undeclared fragment outputs and fail to compile.
        #expect(Model3DDrawPass.writesPathTracingSurface(active:true,albedo:true,emission:true))
        #expect(!Model3DDrawPass.writesPathTracingSurface(active:true,albedo:true,emission:false))
        #expect(!Model3DDrawPass.writesPathTracingSurface(active:true,albedo:false,emission:true))
        #expect(!Model3DDrawPass.writesPathTracingSurface(active:false,albedo:true,emission:true))
        #expect(!Model3DDrawPass.writesPathTracingSurface(nil))
        #expect(PBRMaterial.ShaderFeatures.pathTracingSurface.enablingMacros == ["ADA_PATH_TRACING_SURFACE"])
    }

    @Test func stacklessBVHCoversEveryTriangleAndHasValidEscapes() {
        let input: [PathTracing3DBVH.Triangle] = (0..<39).map { index in
            let x = Float(index % 7) - 4, z = Float(index / 7) - 3
            return .init(vertices:[Vector4(x,0,z,Float(index)),Vector4(x + 0.3,0,z,0),Vector4(x,0.3,z,0)] + Array(repeating:.zero,count:9))
        }
        let bvh = PathTracing3DBVH(input)
        #expect(bvh.nodes.first?.escape == bvh.nodes.count)
        #expect(bvh.triangles.count == input.count)
        #expect(Set(bvh.triangles.map { $0.vertices[0].w }) == Set((0..<39).map(Float.init)))
        #expect(bvh.nodes.reduce(0) { $0 + $1.count } == input.count)
        for (index,node) in bvh.nodes.enumerated() {
            #expect(node.escape > index && node.escape <= bvh.nodes.count)
            #expect(node.count <= 4)
            for triangle in bvh.triangles.dropFirst(node.first).prefix(node.count) {
                #expect(triangle.minimum.x >= node.minimum.x && triangle.maximum.x <= node.maximum.x)
                #expect(triangle.minimum.z >= node.minimum.z && triangle.maximum.z <= node.maximum.z)
            }
        }
        #expect(PathTracing3DBVH([]).nodes.isEmpty)
        var refitted = bvh
        var moved = Array(input.reversed())
        for t in moved.indices { for v in 0..<3 { moved[t].vertices[v] += Vector4(20, 3, -10, 0) } }
        refitted.refit(moved)
        #expect(refitted.nodes[0].minimum == bvh.nodes[0].minimum + Vector3(20, 3, -10))
        #expect(refitted.nodes[0].maximum == bvh.nodes[0].maximum + Vector3(20, 3, -10))
        #expect(Set(refitted.triangles.map { $0.vertices[0].w }) == Set(bvh.triangles.map { $0.vertices[0].w }))
        refitted.refit(Array(moved.prefix(5)))
        #expect(refitted.triangles.count == 5)
    }
}

extension Render3DGPUTests {
    @MainActor @Suite("World path tracing")
    struct PathTracing {
        static func scene(bounces: Int = 1) async throws -> DebugViews.Scene {
            let s = try await BakedLighting.scene(pathTracingPresentation:true)
            try s.configure {
                $0.imageBasedLighting = nil; $0.skybox.isEnabled = false
                $0.fog.isEnabled = false; $0.localShadows.isEnabled = false; $0.shadows.isEnabled = false
                $0.pathTracing = .init(isEnabled:true,samplesPerPixel:4,maximumBounces:bounces,resolutionScale:0.5,historyLimit:16)
            }
            return s
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func stationaryRayQueryBatchChecksMaterialAndViewChanges() async throws {
            let device = try await Self.scene().device
            let material = PBRMaterial()
            material.emissiveFactor = [1, 0, 0]
            material.emissiveStrength = 2
            let mesh = Mesh.generateCube(renderDevice: device)
            var source = Mesh3DRenderSource(
                entity: 17, drawPass: Model3DDrawPass(), mesh: mesh, materials: [material], transform: .identity, bounds: mesh.bounds
            )
            source.instances = [Mesh3DInstance(id: 5), Mesh3DInstance(id: 7, transform: Transform3D(translation: [2, 0, 0]))]
            var inputs = ExtractedMesh3DSources()
            inputs.meshes = [source]
            inputs.transformChanges = []
            inputs.batchRevision = RID()
            let batch = try #require(PathTracing3DScene.Batch(inputs))
            var scene = PathTracing3DScene()
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, prepareEmitters: true, batch: batch)
            let first = scene.generation
            #expect(scene.placements.count == 2 && scene.emitters.count == 24)
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, prepareEmitters: true, batch: batch)
            #expect(scene.generation == first && scene.preparedPartVisitCount == 0)

            material.emissiveStrength = 0
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, prepareEmitters: true, batch: batch)
            #expect(scene.generation > first && scene.emitters.identities.isEmpty)
            material.emissiveStrength = 3
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, prepareEmitters: true, batch: batch)
            #expect(scene.emitters.count == 24)
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, batch: batch)
            #expect(scene.emitters.identities.isEmpty)
            try await scene.prepare([source], skinning: nil, device: device, textureTileSize: 256, hardwareOrder: true, batch: batch)
            #expect(scene.tileSize == 256)

            inputs.pathTracingProxies = [source]
            #expect(PathTracing3DScene.Batch(inputs) == nil)
            inputs.pathTracingProxies = []
            inputs.meshes[0].instances = []
            #expect(PathTracing3DScene.Batch(inputs) == nil)
            try await scene.prepare(inputs.pathTracedMeshes, skinning: nil, device: device, hardwareOrder: true)
            #expect(scene.placements.isEmpty)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func rayQueryBatchRestoresAChangedOverlay() async throws {
            let device = try await Self.scene().device
            let overlay = PBRMaterial()
            let graph = ShaderGraph(target: .pbrSurface, output: "output", nodes: [
                .init(id: "color", operation: .constant, type: .color, value: [0, 0, 0, 1]),
                .init(id: "output", operation: .output, inputs: ["baseColor": .init("color")])
            ])
            let cube = Mesh.generateCube(renderDevice: device)
            var models = cube.models
            var card = try #require(models.first?.parts.first)
            card.materialIndex = 1
            models[0].parts.append(card)
            let mesh = Mesh(models: models)
            let source = Mesh3DRenderSource(
                entity: 18,
                drawPass: Model3DDrawPass(),
                mesh: mesh,
                materials: [PBRMaterial(), overlay],
                transform: .identity,
                bounds: mesh.bounds,
                castShadows: false
            )
            var inputs = ExtractedMesh3DSources()
            inputs.meshes = [source]
            inputs.transformChanges = []
            inputs.batchRevision = RID()
            let batch = try #require(PathTracing3DScene.Batch(inputs))
            var scene = PathTracing3DScene()
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, batch: batch)
            let digest = scene.digest
            try #require(scene.placements.count == 2)

            // Live materials can change between cameras after the same extraction.
            overlay.graphMaterial = try ShaderGraphMaterial(source: .init(graph: graph))
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, batch: batch)
            try #require(scene.placements.count == 1)
            overlay.graphMaterial = nil
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true, batch: batch)
            #expect(scene.placements.count == 2, "A removed raster overlay stayed hidden in the ray-query batch")
            #expect(scene.digest == digest)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func failedRayQueryAtlasReadKeepsThePreviousTileSize() async throws {
            let device = try await Self.scene().device
            let unsupported = Texture2D(descriptor: .init(width: 4, height: 4, pixelFormat: .rgba_16f, textureUsage: [.read], textureType: .texture2D))
            // SAGA image readback supports eight-bit color. A backend with half-float readback cannot trigger this failure.
            guard try await device.readImage(from: unsupported) == nil else {
                return
            }
            let material = PBRMaterial()
            let mesh = Mesh.generateCube(renderDevice: device)
            let source = Mesh3DRenderSource(
                entity: 19, drawPass: Model3DDrawPass(), mesh: mesh, materials: [material], transform: .identity, bounds: mesh.bounds
            )
            var scene = PathTracing3DScene()
            try await scene.prepare([source], skinning: nil, device: device, hardwareOrder: true)
            let atlas = try #require(scene.atlas)
            try #require(scene.tileSize == 128 && atlas.height == 128)
            material.baseColorTexture = unsupported
            do {
                try await scene.prepare([source], skinning: nil, device: device, textureTileSize: 256, hardwareOrder: true)
                Issue.record("Expected unsupported texture readback to fail")
            } catch PathTracing3DError.unsupported(let reason) {
                #expect(reason.contains("Cannot read a material texture"))
            }
            #expect(scene.digest == nil)
            #expect(scene.tileSize == 128 && scene.atlas === atlas, "Failed texture read published a new tile size")
            material.baseColorTexture = nil
            try await scene.prepare([source], skinning: nil, device: device, textureTileSize: 256, hardwareOrder: true)
            #expect(scene.tileSize == 256 && scene.atlas?.height == 256)
        }

        static func receiver(_ s: DebugViews.Scene, metal: Float = 0) -> PBRMaterial {
            let pbr = PBRMaterial(); pbr.baseColorFactor = .one; pbr.metallicFactor = metal; pbr.roughnessFactor = metal > 0 ? 0.04 : 1
            s.app.main.spawn("Receiver") { Mesh3DComponent(mesh:BakedLighting.quad(device:s.device),materials:[pbr]); Transform() }
            return pbr
        }
        static func stats(_ s: DebugViews.Scene) throws -> Render3DPathTracingStatistics {
            try #require(s.app.getSubworldBuilder(by:.renderWorld)?.getResource(Render3DPathTracingStatistics.self))
        }
        static func red(_ image: Image) -> Float {
            var sum: Float = 0
            for y in 225..<255 { for x in 305..<335 { sum += image.getPixel(x:x,y:y).red } }
            return sum / 900
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func deferredCameraProxiesKeepLiveCameraHistory() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            _ = try await scene.render(.none, frames: 3)
            let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            let extracted = try #require(world.getEntities().first { $0.components[ExtractedCameraSource.self]?.entityId == scene.camera.id })
            let statistics = try Self.stats(scene)
            let key = String(scene.camera.id)
            let before = try #require(statistics.snapshots[key])
            let targets = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id]?.targets)
            let output = try #require(extracted.components[RenderViewTarget.self])
            let camera = try #require(extracted.components[Camera.self])
            let source = try #require(extracted.components[ExtractedCameraSource.self])
            extracted.components[RenderViewTarget.self] = nil
            extracted.components[Camera.self] = nil
            extracted.components[ExtractedCameraSource.self] = nil
            let node = PathTracing3DRenderNode()
            node.update(from: world)
            #expect(statistics.snapshots[key]?.encodedFrames == before.encodedFrames)
            let retained = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id]?.targets)
            #expect(targets.map(ObjectIdentifier.init) == retained.map(ObjectIdentifier.init))
            extracted.components[RenderViewTarget.self] = output
            extracted.components[Camera.self] = camera
            extracted.components[ExtractedCameraSource.self] = source
            _ = try await scene.render(.none, frames: 1)
            #expect(try #require(statistics.snapshots[key]).encodedFrames > before.encodedFrames)
            scene.camera.components[Camera.self] = nil
            try await scene.app.update()
            node.update(from: world)
            #expect(statistics.snapshots[key] == nil)
            #expect(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id] == nil)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func interactiveTransportSamplesAnOffscreenEmissiveSurface() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            let emitter = PBRMaterial()
            emitter.emissiveFactor = [1, 0, 0]
            emitter.emissiveStrength = 32
            emitter.doubleSided = true
            scene.app.main.spawn("Small emissive panel") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [0.5, 0.5, 0.05], renderDevice: scene.device), materials: [emitter])
                Transform(position: [0.8, 0, -3.6])
            }
            try scene.configure {
                $0.pathTracing.intersection = .software
                $0.pathTracing.denoiser = .off
            }
            let reference = try await scene.render(.none, frames: 8)
            let settings = try JSONDecoder().decode(
                PathTracing3D.self,
                from: Data(#"{"isEnabled":true,"transport":"interactive","radianceCache":false,"intersection":"software","denoiser":"off","samplesPerPixel":4,"maximumBounces":1}"#.utf8)
            )
            try scene.configure { $0.pathTracing = settings }
            let interactive = try await scene.render(.none, frames: 16)
            let status = try #require(Self.stats(scene).snapshots[String(scene.camera.id)])
            #expect(status.failure == nil)
            #expect(Self.red(interactive) > Self.red(reference) + 0.025, "Direct emissive sampling lights the receiver at one interaction")
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func boundedLightSamplingConvergesToAnalyticReference() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            try scene.configure {
                $0.pathTracing.intersection = .software
                $0.pathTracing.denoiser = .off
                $0.pathTracing.samplesPerPixel = 1
                $0.pathTracing.historyLimit = 32
            }
            let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            func image(_ mode: PathTracingTransport, lamps: Int) async throws -> Image {
                try scene.configure { $0.pathTracing.transport = mode }
                let timings = Render3DPerformanceMetrics(warmupSamples: 4)
                world.insertResource(timings)
                let start = ContinuousClock.now
                let image = try await scene.render(.none, frames: 24)
                let elapsed = start.duration(to: .now)
                let gpu = timings.samples.first { $0.pass == "pathTracing" }?.averageMilliseconds
                print("Path tracing \(mode.rawValue), \(lamps) lights: \(elapsed) wall, GPU ms \(String(describing: gpu))")
                return image
            }
            for i in 0..<32 {
                let position = i == 0 ? Vector3(0, 0, -2) : Vector3(Float(i % 8 - 4) * 0.6, Float(i / 8 - 2) * 0.45, -2.2)
                scene.app.main.spawn("Comparison point \(i)") {
                    PointLightComponent(intensity: i == 0 ? 12 : 4, range: 8)
                    Transform(position: position)
                }
                if i != 0 && i != 31 { continue }
                let reference = try await image(.exhaustive, lamps: i + 1)
                let sampled = try await image(.interactive, lamps: i + 1)
                let expected = Self.red(reference)
                let actual = Self.red(sampled)
                #expect(expected > 0.015 && actual.isFinite)
                #expect(abs(actual - expected) < max(0.02, expected * 0.2))
            }
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func lightTableIsReusedUntilLightsChange() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            let lamp = scene.app.main.spawn("Table lamp") { PointLightComponent(intensity:80,range:20); Transform(position:[0,1,-2]) }
            let bright = try await scene.render(.none, frames: 4)
            let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            let entry = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id])
            let table = try #require(entry.lightTable)
            #expect(entry.lightTableBuilds == 1)
            _ = try await scene.render(.none, frames: 3)
            let retained = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id])
            #expect(retained.lightTableBuilds == 1)
            #expect(retained.lightTable === table)
            // A changed light must never overwrite the table the preceding frame may still read.
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity:40,range:20)
            _ = try await scene.render(.none, frames: 1)
            let changed = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id])
            #expect(changed.lightTableBuilds == 2)
            #expect(changed.lightTable !== table)

            // Further changes must upload new data even when the allocation can be recycled.
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity: 10, range: 20)
            _ = try await scene.render(.none, frames: 2)
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity: 0.1, range: 20)
            let dim = try await scene.render(.none, frames: 2)
            let latest = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id])
            #expect(latest.lightTable !== table)
            #expect(Self.red(dim) < Self.red(bright))
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func changingLightsRecycleRetiredTables() async throws {
            let scene = try await Self.scene()
            defer { withExtendedLifetime(scene) {} }
            let pool = PathTracing3DLightTablePool()
            let held = PathTracing3DScene.dataTexture([], label: "Held table")
            let current = PathTracing3DScene.dataTexture([], label: "Current table")
            #expect(pool.exchange(held, rows: 1) == nil)

            // Control ownership directly. GPU completion callbacks need not run by a particular frame.
            weak var retired: Texture2D?
            do {
                let prior = PathTracing3DScene.dataTexture([], label: "Previous table")
                retired = prior
                #expect(pool.exchange(prior, rows: 1) == nil)
            }
            let recycled = try #require(pool.exchange(current, rows: 1))
            #expect(recycled === retired, "An idle light table should be recycled")
            #expect(recycled !== held && recycled !== current)
            #expect(pool.exchange(recycled, rows: 2) == nil)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func portableHistorySurvivesMotionButRestartsWhenALightChanges() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            try scene.configure { $0.pathTracing.denoiser = .portable }
            let lamp = scene.app.main.spawn("Moving lamp") { PointLightComponent(intensity:80,range:20); Transform(position:[0,1,-2]) }
            _ = try await scene.render(.none, frames: 4)
            let key = String(scene.camera.id)
            let before = try #require(Self.stats(scene).snapshots[key])
            #expect(before.denoiser == PathTracingDenoiser.portable.rawValue && before.failure == nil)
            // Reprojection keeps history through camera and light motion.
            lamp.components[Transform.self] = Transform(position:[0.3,1,-2])
            if var transform = scene.camera.components[Transform.self] {
                transform.position += Vector3(0.05, 0, 0)
                scene.camera.components[Transform.self] = transform
            }
            _ = try await scene.render(.none, frames: 3)
            #expect(try #require(Self.stats(scene).snapshots[key]).historyResets == before.historyResets)
            // Retuning a light restarts it, so a switched-off or dimmed lamp never lingers.
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity:20,range:20)
            _ = try await scene.render(.none, frames: 1)
            #expect(try #require(Self.stats(scene).snapshots[key]).historyResets == before.historyResets + 1)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func referenceAccumulationRestartsOnCameraMotion() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            try scene.configure { $0.pathTracing.denoiser = .off }
            _ = try await scene.render(.none, frames: 3)
            let key = String(scene.camera.id)
            let before = try #require(Self.stats(scene).snapshots[key])
            #expect(before.denoiser == PathTracingDenoiser.off.rawValue)
            if var transform = scene.camera.components[Transform.self] {
                transform.position += Vector3(0.05, 0, 0)
                scene.camera.components[Transform.self] = transform
            }
            // The moved transform reaches the extracted camera within two frames.
            _ = try await scene.render(.none, frames: 2)
            #expect(try #require(Self.stats(scene).snapshots[key]).historyResets > before.historyResets)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func portableOutputIsFiniteAndConvergesTowardReference() async throws {
            let scene = try await Self.scene()
            let pbr = Self.receiver(scene)
            pbr.baseColorFactor = [0.9, 0.2, 0.1, 1]
            _ = scene.app.main.spawn("Lamp") { PointLightComponent(intensity:80,range:20); Transform(position:[0,1,-2]) }
            try scene.configure { $0.pathTracing.denoiser = .portable }
            let portable = try await scene.render(.none, frames: 12)
            try scene.configure { $0.pathTracing.denoiser = .off }
            let reference = try await scene.render(.none, frames: 16)
            for y in stride(from: 0, to: 480, by: 16) {
                for x in stride(from: 0, to: 640, by: 16) {
                    let pixel = portable.getPixel(x: x, y: y)
                    #expect(pixel.red.isFinite && pixel.green.isFinite && pixel.blue.isFinite)
                }
            }
            // Demodulation keeps the surface colour; the denoised light matches the converged reference closely.
            let denoised = Self.red(portable), converged = Self.red(reference)
            #expect(converged > 0.05)
            #expect(abs(denoised - converged) < max(0.05, converged * 0.15))
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func unavailableRayReconstructionFallsBackToPortable() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            // The test camera has no DLSS temporal upscaling, so Ray Reconstruction cannot run.
            try scene.configure { $0.pathTracing.denoiser = .rayReconstruction }
            _ = try await scene.render(.none, frames: 2)
            let status = try #require(Self.stats(scene).snapshots[String(scene.camera.id)])
            #expect(status.denoiser == PathTracingDenoiser.portable.rawValue)
            #expect(status.denoiserFallback != nil)
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil))
        func offscreenDisplayBackpressureKeepsCameraTargetsAndHistory() async throws {
            let scene = try await Self.scene()
            _ = Self.receiver(scene)
            _ = try await scene.render(.none, frames: 3)
            let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
            try #require(world.getResource(WindowSurfaces.self)?.allowsWindowRendering == false)
            let statistics = try Self.stats(scene)
            let key = String(scene.camera.id)
            let before = try #require(statistics.snapshots[key])
            let history = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id]?.targets)
            let target = try #require(world.getResource(ExtractedCameraRenderViewTargets.self)?.targets[scene.camera.id]?.sceneColor3DTexture)
            let original = try #require(scene.camera.components[Camera.self])
            var suspended = original
            suspended.renderTarget = .window(.primary)
            scene.camera.components[Camera.self] = suspended
            // This is the same temporary retarget used by SceneView's full display ring.
            try await scene.app.update()
            #expect(statistics.snapshots[key]?.encodedFrames == before.encodedFrames)
            #expect(world.getResource(ExtractedCameraRenderViewTargets.self)?.targets[scene.camera.id]?.sceneColor3DTexture === target)
            let retained = try #require(world.getResource(PathTracing3DViews.self)?.entries[scene.camera.id]?.targets)
            #expect(history.map(ObjectIdentifier.init) == retained.map(ObjectIdentifier.init))
            scene.camera.components[Camera.self] = original
            _ = try await scene.render(.none, frames: 1)
            #expect(try #require(statistics.snapshots[key]).encodedFrames > before.encodedFrames)
        }

        @Test(.enabled(if:GoldenFrame.activeBackend != nil))
        func realOffscreenBlockerShadowsWithoutAnyShadowMapsAndLightOffClearsHistory() async throws {
            let s = try await Self.scene(); _ = Self.receiver(s)
            let lamp = s.app.main.spawn("Offscreen point") { PointLightComponent(intensity:400,range:20); Transform(position:[-6,0,-6]) }
            let lit = try await s.render(.none,frames:3)
            let blocker = s.app.main.spawn("Blocker behind camera") {
                Mesh3DComponent(mesh:Mesh.generateCube(size:[1,4,1],renderDevice:s.device),materials:[PBRMaterial()])
                Transform(position:[-4,0,-4])
            }
            let blocked = try await s.render(.none,frames:2)
            #expect(Self.red(lit) > Self.red(blocked) + 0.1,"Actual offscreen triangles must block a light without a shadow atlas")
            var mesh = try #require(blocker.components[Mesh3DComponent.self]); mesh.castShadows = false; blocker.components[Mesh3DComponent.self] = mesh
            let restored = try await s.render(.none,frames:2)
            #expect(Self.red(restored) > Self.red(blocked) + 0.1)
            let stats = try Self.stats(s)
            #expect(stats.snapshots.values.allSatisfy { $0.failure == nil && $0.encodedFrames >= 7 && $0.historyResets >= 3 && $0.triangles >= 14 })
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity:0,range:20)
            let off = try await s.render(.none,frames:1)
            #expect(Self.red(off) < 0.01,"Turning the lamp off must discard the previous lit history immediately")
            try s.configure { $0.pathTracing.isEnabled = false }
            _ = try await s.render(.none,frames:1)
            #expect(stats.snapshots.isEmpty)
            try FileManager.default.createDirectory(at:GoldenFrame.outputDirectory,withIntermediateDirectories:true)
            try lit.writePNG(to:GoldenFrame.outputDirectory.appendingPathComponent("path-point.png"))
            try blocked.writePNG(to:GoldenFrame.outputDirectory.appendingPathComponent("path-offscreen-blocker.png"))
        }

        @Test(.enabled(if:GoldenFrame.activeBackend != nil))
        func hiddenWallBouncesLightAndMetalReflectsGeometryBehindCamera() async throws {
            let s = try await Self.scene(bounces:3); let receiver = Self.receiver(s)
            let red = PBRMaterial(); red.baseColorFactor = [0.9,0.01,0.005,1]; red.metallicFactor = 0; red.roughnessFactor = 1
            s.app.main.spawn("Hidden red wall") { Mesh3DComponent(mesh:Mesh.generateCube(size:[16,16,0.1],renderDevice:s.device),materials:[red]); Transform(position:[0,0,-4.55]) }
            let lamp = s.app.main.spawn("Hidden local lamp") { PointLightComponent(intensity:80,range:2); Transform(position:[0,0,-3.8]) }
            try s.configure { $0.pathTracing.maximumBounces = 1 }
            let direct = try await s.render(.none,frames:3)
            try s.configure { $0.pathTracing.maximumBounces = 3; $0.pathTracing.samplesPerPixel = 8 }
            let bounce = try await s.render(.none,frames:16)
            #expect(Self.red(bounce) > Self.red(direct) + 0.02,"A receiver outside the light range must see bounce from a wall behind the camera")
            red.emissiveFactor = [1,0.005,0.001]; red.emissiveStrength = 3
            lamp.components[PointLightComponent.self] = PointLightComponent(intensity:0,range:2)
            receiver.metallicFactor = 1; receiver.roughnessFactor = 0.04
            let reflection = try await s.render(.none,frames:4)
            let pixel = reflection.getPixel(x:320,y:240)
            #expect(pixel.red > pixel.green + 0.1 && pixel.red > 0.2,"A mirror must reflect offscreen emissive triangles")
            try bounce.writePNG(to:GoldenFrame.outputDirectory.appendingPathComponent("path-hidden-bounce.png"))
            try reflection.writePNG(to:GoldenFrame.outputDirectory.appendingPathComponent("path-hidden-reflection.png"))
        }

        @Test(.enabled(if:GoldenFrame.activeBackend != nil))
        func atlasQualityChangeRetainsFineTextureDetailAndResetsHistory() async throws {
            let s = try await Self.scene()
            let pbr = Self.receiver(s)
            var pixels = [UInt8](repeating: 255, count: 512 * 512 * 4)
            for y in 0..<512 { for x in 0..<512 {
                let i = (y * 512 + x) * 4
                pixels[i] = x % 4 < 2 ? 255 : 0
                pixels[i + 1] = 0
                pixels[i + 2] = x % 4 < 2 ? 0 : 255
            } }
            pbr.baseColorTexture = Texture2D(image: Image(width:512,height:512,data:Data(pixels)))
            _ = try await s.render(.none,frames:3)
            let world = try #require(s.app.getSubworldBuilder(by:.renderWorld))
            let low = try #require(world.getResource(PathTracing3DViews.self)?.scene.atlas)
            #expect(low.width == 2048)
            try s.configure { $0.pathTracing.textureTileSize = 512 }
            _ = try await s.render(.none,frames:1)
            let high = try #require(world.getResource(PathTracing3DViews.self)?.scene.atlas)
            #expect(high.width == 8192 && high !== low)
            let image = try #require(try await s.device.readImage(from:high))
            #expect(image.getPixel(x:0,y:0).red > 0.9)
            #expect(image.getPixel(x:2,y:0).blue > 0.9, "Fine blue stripes must survive the high-quality atlas.")
            #expect(try Self.stats(s).snapshots.values.allSatisfy { $0.accumulatedFrames == 1 && $0.failure == nil })
        }

        @Test(.enabled(if:GoldenFrame.activeBackend != nil))
        func spotConeTextureAtlasAndResizeWork() async throws {
            let s = try await Self.scene(); let pbr = Self.receiver(s)
            pbr.baseColorTexture = Texture2D(image:Image(width:2,height:2,color:Color(0.9,0.01,0.005,1)))
            let lamp = s.app.main.spawn("Spot behind camera") {
                SpotLightComponent(intensity:400,range:20,innerConeAngle:15,outerConeAngle:25)
                Transform(rotation:Quat(axis:.up,angle:Float.pi / 4),position:[-6,0,-6])
            }
            let on = try await s.render(.none,frames:3)
            #expect(try Self.stats(s).snapshots.values.allSatisfy { $0.failure == nil && $0.encodedFrames > 0 })
            let pixel = on.getPixel(x:320,y:240)
            #expect(pixel.red > pixel.green + 0.1)
            lamp.components[Transform.self] = Transform(rotation:Quat(axis:.up,angle:Float.pi * 1.25),position:[-6,0,-6])
            let off = try await s.render(.none,frames:1)
            #expect(Self.red(off) < 0.01)
            try s.configure { $0.pathTracing.resolutionScale = 0.25 }
            _ = try await s.render(.none,frames:1)
            #expect(try Self.stats(s).snapshots.values.allSatisfy { $0.width == 160 && $0.height == 120 && $0.accumulatedFrames == 1 && $0.failure == nil })
        }

        @Test(.enabled(if:GoldenFrame.activeBackend != nil), arguments:[false,true])
        func cosmeticGraphsCompositeAfterTracingAndRespectOpaqueDepth(blended: Bool) async throws {
            let s = try await Self.scene(); _ = Self.receiver(s)
            var graph = ShaderGraph(target:.pbrSurface,output:"output",nodes:[
                .init(id:"green",operation:.constant,type:.vector3,value:[0,3,0]),
                .init(id:"black",operation:.constant,type:.color,value:[0,0,0,1]),
                .init(id:"output",operation:.output,inputs:["baseColor":.init("black"),"emission":.init("green")])
            ])
            graph.renderSettings.mode = blended ? .blend : .opaque
            graph.renderSettings.doubleSided = true
            let instance = try ShaderGraphMaterial(source:.init(graph:graph))
            let material = PBRMaterial(); material.graphMaterial = instance; material.metallicFactor = 0
            let card = s.app.main.spawn("Cosmetic graph") {
                Mesh3DComponent(mesh:BakedLighting.quad(device:s.device),materials:[material],castShadows:false,receiveShadows:false)
                Transform(position:[0,0,-0.5])
            }
            let front = try await s.render(.none,frames:6)
            let pixel = front.getPixel(x:320,y:240)
            #expect(pixel.green > pixel.red + 0.3 && pixel.green > 0.5)
            #expect(try Self.stats(s).snapshots.values.allSatisfy { $0.failure == nil && $0.encodedFrames >= 6 && $0.triangles == 2 })
            #expect(instance.compilationError == nil && instance.hasPreparedPipeline)
            card.components[Transform.self] = Transform(position:[0,0,0.5])
            let behind = try await s.render(.none,frames:2)
            #expect(behind.getPixel(x:320,y:240).green < 0.01,"The graph pass must load opaque depth and never clear traced HDR")
        }
    }
}
#endif
