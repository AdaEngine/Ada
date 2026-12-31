#if os(macOS) || os(Windows) || os(Linux)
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
    /// A closed white room lit only by the environment, with the camera inside looking at the far wall.
    @MainActor
    @Suite("Dynamic global illumination", .enabled(if: GoldenFrame.isEnabled))
    struct DynamicGlobalIllumination {
        @MainActor
        struct Room {
            let scene: DebugViews.Scene
            let farWall: Entity
            let nearWall: Entity
            let ceiling: Entity
            let leftWall: Entity
            let rightWall: Entity
            let floor: Entity
            let material: PBRMaterial

            /// Every surface of the room.
            var shell: [Entity] { [farWall, nearWall, ceiling, leftWall, rightWall, floor] }

            /// Paired measurements need the same sampling history. Build the actual fields
            /// together so background completion cannot shift one room by a frame.
            func synchronizeMeshFields(extraMeshes: Int = 0) throws {
                let world = try #require(scene.app.getSubworldBuilder(by: .renderWorld)?.main)
                let registry = MeshDistanceFieldRegistry3D(maximumConcurrentBuilds: shell.count + extraMeshes) { build in build() }
                world.insertResource(registry)
            }

            var statistics: Render3DGlobalIlluminationStatistics? {
                scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(Render3DGlobalIlluminationStatistics.self)
            }

            var snapshot: Render3DGlobalIlluminationStatistics.Snapshot? {
                statistics?.snapshots["\(scene.camera.id)"]
            }

            /// The distance volumes that are allocated, by camera.
            var volumes: [Entity.ID: SceneDistanceFieldResources3D.Volumes]? {
                scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SceneDistanceFieldResources3D.self)?.volumes
            }

            /// The radiance volumes of the surface cache that are allocated, by camera.
            var cacheVolumes: [Entity.ID: SurfaceCacheResources3D.Volumes]? {
                scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SurfaceCacheResources3D.self)?.volumes
            }

            func setMethod(_ method: GlobalIlluminationMethod3D) throws {
                try scene.configure { $0.globalIllumination = method }
            }

            func render(frames: Int) async throws -> Image {
                try await scene.render(.none, frames: frames)
            }

            /// Renders until every mesh field is built and the volume has nothing left to fill, then lets the history settle.
            func settle() async throws -> Image {
                var quietFrames = 0
                for _ in 0..<600 {
                    try await scene.app.update()
                    let quiet = snapshot.map { $0.pendingMeshes == 0 && $0.updatedBricks == 0 } ?? false
                    quietFrames = quiet ? quietFrames + 1 : 0
                    if quietFrames == 3 {
                        break
                    }
                    try await Task.sleep(for: .milliseconds(5))
                }
                return try await render(frames: 30)
            }
        }

        static let wallPixel = (x: 320, y: 200)
        static let floorPixel = (x: 320, y: 440)
        static let ceilingPixel = (x: 320, y: 20)

        /// The render scale of temporal upscaling for the rooms built in this task, if they upscale (User Story 5.2).
        @TaskLocal static var temporalRenderScale: Float?

        static func room(offset: Vector3 = .zero, thickness: Float = 0.3) async throws -> Room {
            let scene = try await BakedLighting.scene(temporalRenderScale: Self.temporalRenderScale)
            let white = Texture2D(image: Image(width: 1, height: 1, color: .white))
            let sky = BakedLighting.texture(width: 2, height: 1) { _, _ in [0.8, 0.8, 0.8, 1] }
            let black = BakedLighting.texture(width: 2, height: 2) { _, _ in [0, 0, 0, 1] }
            try scene.configure {
                $0.imageBasedLighting = .init(asset: AssetHandle(ImageBasedLighting3D(irradiance: sky, specular: black, brdf: black, specularLevels: 2)))
                $0.postProcess.toneMapper = ToneMapper3D.none
                $0.antiAliasing = .none
            }
            scene.camera.components[Transform.self] = Transform(position: offset + [0, 0, -1.5])
            let material = PBRMaterial()
            material.baseColorFactor = .one
            material.baseColorTexture = white
            material.metallicFactor = 0
            material.roughnessFactor = 1
            // The interior spans 4 x 3 x 4 metres around the offset.
            func wall(_ name: String, _ size: Vector3, _ position: Vector3) -> Entity {
                scene.app.main.spawn(name) {
                    Mesh3DComponent(mesh: Mesh.generateCube(size: size, renderDevice: scene.device), materials: [material])
                    Transform(position: offset + position)
                }
            }
            let side = thickness / 2
            let farWall = wall("Far wall", [4.6, 3.6, thickness], [0, 0, 2 + side])
            let nearWall = wall("Near wall", [4.6, 3.6, thickness], [0, 0, -2 - side])
            let ceiling = wall("Ceiling", [4.6, thickness, 4.6], [0, 1.5 + side, 0])
            let floor = wall("Floor", [4.6, thickness, 4.6], [0, -1.5 - side, 0])
            let leftWall = wall("Left wall", [thickness, 3.6, 4.6], [2 + side, 0, 0])
            let rightWall = wall("Right wall", [thickness, 3.6, 4.6], [-2 - side, 0, 0])
            return Room(scene: scene, farWall: farWall, nearWall: nearWall, ceiling: ceiling, leftWall: leftWall, rightWall: rightWall, floor: floor, material: material)
        }

        /// Linear green radiance of a pixel; the presented image is sRGB encoded.
        static func light(_ image: Image, _ pixel: (x: Int, y: Int)) -> Float {
            let value = image.getPixel(x: pixel.x, y: pixel.y).green
            return value <= 0.04045 ? value / 12.92 : Foundation.pow((value + 0.055) / 1.055, 2.4)
        }

        static func save(_ image: Image, _ name: String) throws {
            try FileManager.default.createDirectory(at: GoldenFrame.outputDirectory, withIntermediateDirectories: true)
            try image.writePNG(to: GoldenFrame.outputDirectory.appendingPathComponent("\(name).png"))
        }

        @Test("With the method off nothing is allocated and disabling it again restores the same pixels")
        func offPath() async throws {
            let room = try await Self.room()
            let before = try await room.render(frames: 4)
            let views = room.scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SceneDistanceField3DViews.self)
            #expect(views?.activeViews.isEmpty == true)
            #expect(room.statistics?.snapshots.isEmpty == true)
            #expect(room.volumes?.isEmpty == true)
            #expect(room.cacheVolumes?.isEmpty == true, "The surface cache allocates nothing while the method is off.")
            // The views are a value: read them again after each change.
            func probeCounters() async throws -> ScreenProbeCounters? {
                let views = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SkyVisibility3DViews.self))
                return try await views.screenProbeCounters(view: room.scene.camera.id)
            }
            #expect(try await probeCounters() == nil, "No probes exist while the method is off.")

            try room.setMethod(.dynamic)
            _ = try await room.settle()
            #expect(views?.activeViews == [room.scene.camera.id])
            #expect(room.volumes?.keys.contains(room.scene.camera.id) == true)
            #expect(room.cacheVolumes?.keys.contains(room.scene.camera.id) == true)
            #expect(room.snapshot?.active == .dynamic)
            #expect(try await probeCounters() != nil)
            // The public status reports the same probes (FR-312).
            let published = try await room.statistics?.screenProbeCounters(for: room.scene.camera.id)
            #expect((published?.validProbes ?? 0) > 0, "The public counters see the placed probes: \(String(describing: published))")
            let snapshot = try #require(room.snapshot)
            #expect(snapshot.regularProbes > 0)
            #expect(snapshot.probeMemoryBytes > 0 && snapshot.probeMemoryBytes < snapshot.memoryBytes, "\(snapshot)")

            try room.setMethod(.off)
            let after = try await room.render(frames: 4)
            #expect(views?.activeViews.isEmpty == true)
            #expect(room.statistics?.snapshots.isEmpty == true)
            #expect(room.volumes?.isEmpty == true)
            #expect(room.cacheVolumes?.isEmpty == true)
            #expect(try await probeCounters() == nil, "Turning the method off releases the probes.")
            #expect(try await room.statistics?.screenProbeCounters(for: room.scene.camera.id) == nil)
            #expect(GoldenFrame.compare(after, before, tolerance: GoldenFrame.activeTolerance).passes(GoldenFrame.activeTolerance))
        }

        @Test("A closed room receives at most five percent of open sky light")
        func closedRoom() async throws {
            let room = try await Self.room()
            let open = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            let closed = try await room.settle()
            try Self.save(open, "gi-room-off")
            try Self.save(closed, "gi-room-closed")
            #expect(Self.light(open, Self.wallPixel) > 0.2)
            #expect(Self.light(closed, Self.wallPixel) <= Self.light(open, Self.wallPixel) * 0.05)
            #expect(Self.light(closed, Self.floorPixel) <= Self.light(open, Self.floorPixel) * 0.05)
            // No part of the interior, corners included, exceeds the limit.
            #expect(Self.brightest(closed) <= Self.light(open, Self.wallPixel) * 0.05)
            let snapshot = try #require(room.snapshot)
            #expect(snapshot.requested == .dynamic && snapshot.active == .dynamic && snapshot.fallbackReason == nil)
            #expect(snapshot.representedMeshes > 0 && snapshot.excludedMeshes == 0 && snapshot.droppedInstances == 0)
            // Specification 013, SC-204: the field, the surface cache and the screen targets of one view.
            #expect(snapshot.memoryBytes > 0 && snapshot.memoryBytes <= 256 * 1024 * 1024)
        }

        @Test("CORTAO preserves dynamic sky occlusion in a closed room")
        func cortaoPreservesDynamicSkyOcclusion() async throws {
            let room = try await Self.room()
            let open = try await room.render(frames: 4)
            let skyLight = Self.light(open, Self.wallPixel)
            try #require(skyLight > 0.2)

            try room.setMethod(.dynamic)
            try room.scene.configure {
                $0.ambientOcclusion = ScreenSpaceAO3D(isEnabled: true, technique: .cortao, bentNormals: true)
            }
            let closed = try await room.settle()
            try #require(room.snapshot?.active == .dynamic)
            let world = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
            let scratch = try #require(world.getResource(ScreenQuality3DScratch.self))
            try #require(scratch.bentNormalViews.contains(room.scene.camera.id), "CORTAO must have produced its bent normals")
            try Self.save(closed, "gi-room-cortao-closed")
            let brightest = Self.brightest(closed)
            #expect(brightest <= skyLight * 0.05, "CORTAO restored blocked sky light: \(brightest) versus \(skyLight) unoccluded")
        }

        @Test("Removing and returning walls settles within thirty frames")
        func runtimeEdits() async throws {
            let room = try await Self.room()
            let open = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            _ = try await room.settle()

            let nearTransform = try #require(room.nearWall.components[Transform.self])
            let ceilingTransform = try #require(room.ceiling.components[Transform.self])
            room.nearWall.components[Transform.self] = Transform(position: [0, 0, -40])
            room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
            let opened = try await room.render(frames: 30)
            try Self.save(opened, "gi-room-opened")
            #expect(Self.light(opened, Self.floorPixel) >= Self.light(open, Self.floorPixel) * 0.2)

            room.nearWall.components[Transform.self] = nearTransform
            room.ceiling.components[Transform.self] = ceilingTransform
            let returned = try await room.render(frames: 30)
            #expect(Self.light(returned, Self.floorPixel) <= Self.light(open, Self.floorPixel) * 0.08)
        }

        @Test("Lighting stays correct after the camera travels farther than the covered range")
        func cameraTravel() async throws {
            let room = try await Self.room(offset: [60, 0, 0])
            let inside = try #require(room.scene.camera.components[Transform.self])
            let open = try await room.render(frames: 4)
            room.scene.camera.components[Transform.self] = Transform(position: [0, 0, -1.5])
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            for step in 1...60 {
                room.scene.camera.components[Transform.self] = Transform(position: [Float(step), 0, -1.5])
                try await room.scene.app.update()
                #expect((room.snapshot?.updatedBricks ?? 0) <= 512)
            }
            room.scene.camera.components[Transform.self] = inside
            let arrived = try await room.render(frames: 30)
            try Self.save(arrived, "gi-room-travel")
            #expect(Self.light(arrived, Self.wallPixel) <= Self.light(open, Self.wallPixel) * 0.05)
        }

        @Test("Walls thinner than a voxel still block the sky")
        func thinWalls() async throws {
            let room = try await Self.room(thickness: 0.02)
            let open = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            let closed = try await room.settle()
            try Self.save(closed, "gi-room-thin")
            #expect(Self.light(closed, Self.wallPixel) <= Self.light(open, Self.wallPixel) * 0.05)
            #expect(Self.brightest(closed) <= Self.light(open, Self.wallPixel) * 0.05)
        }

        @Test("Baked lighting and emission are not attenuated")
        func bakedLightAndEmission() async throws {
            let room = try await Self.room()
            let baked = PBRMaterial()
            baked.baseColorFactor = .one
            baked.metallicFactor = 0
            baked.roughnessFactor = 1
            baked.lightmapTexture = BakedLighting.texture(width: 2, height: 2) { _, _ in [0.4, 0.4, 0.4, 1] }
            room.scene.app.main.spawn("Lightmapped panel") {
                Mesh3DComponent(mesh: BakedLighting.quad(device: room.scene.device), materials: [baked])
                Transform(position: [0, 0, 1.5])
            }
            let emitter = PBRMaterial()
            emitter.baseColorFactor = [0, 0, 0, 1]
            emitter.emissiveFactor = [0.5, 0.5, 0.5]
            emitter.emissiveStrength = 1
            room.scene.app.main.spawn("Emitter") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [1, 0.3, 0.3], renderDevice: room.scene.device), materials: [emitter])
                Transform(position: [0, -1.1, 0.8])
            }
            let before = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            let after = try await room.settle()
            let emitterPixel = try #require(Self.brightestRow(before, x: 320, from: 300, to: 440))
            #expect(Self.light(before, Self.wallPixel) > 0.1)
            #expect(abs(Self.light(after, Self.wallPixel) - Self.light(before, Self.wallPixel)) < 0.02)
            #expect(Self.light(after, (320, emitterPixel)) >= Self.light(before, (320, emitterPixel)) * 0.7)
        }

        @Test("A blended surface keeps unattenuated sky light")
        func blendedSurface() async throws {
            let room = try await Self.room()
            let glass = PBRMaterial()
            glass.baseColorFactor = .one
            glass.metallicFactor = 0
            glass.roughnessFactor = 1
            glass.alphaMode = .blend
            room.scene.app.main.spawn("Blended pane") {
                Mesh3DComponent(mesh: BakedLighting.quad(device: room.scene.device, uv1: false), materials: [glass])
                Transform(position: [0, 0, 1])
            }
            let before = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            let after = try await room.settle()
            #expect(abs(Self.light(after, Self.wallPixel) - Self.light(before, Self.wallPixel)) < 0.02)
            #expect(Self.light(after, Self.floorPixel) <= Self.light(before, Self.floorPixel) * 0.05)
        }

        @Test("Occlusion in an opened room has no hard edges and no black seams")
        func openedRoomIsSmooth() async throws {
            let room = try await Self.room()
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            room.nearWall.components[Transform.self] = Transform(position: [0, 0, -40])
            room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
            let opened = try await room.settle()
            try Self.save(opened, "gi-room-smooth")
            let wall = Self.light(opened, Self.wallPixel)
            #expect(Self.largestStep((135...505).map { Self.light(opened, ($0, 200)) }) <= wall * 0.25)
            #expect(Self.largestStep((392...470).map { Self.light(opened, (320, $0)) }) <= wall * 0.25)
            // Floor points 3 cm from the corner with a side wall, 2.5 to 3.3 metres ahead.
            var darkest = Float.greatestFiniteMagnitude
            for step in 0...16 {
                let depth: Float = 2.5 + Float(step) * 0.05
                let column: Float = 320 - 675.7 / depth
                let row: Float = 240 + 514.5 / depth
                darkest = min(darkest, Self.light(opened, (Int(column), Int(row))))
            }
            #expect(darkest >= wall * 0.15)
        }

        @Test("Path tracing keeps ordinary lighting and the status says why")
        func pathTracingFallback() async throws {
            let room = try await Self.room()
            try room.setMethod(.dynamic)
            try room.scene.configure { $0.pathTracing.isEnabled = true }
            _ = try await room.render(frames: 4)
            let snapshot = try #require(room.snapshot)
            #expect(snapshot.requested == .dynamic && snapshot.active == .off)
            #expect(snapshot.fallbackReason?.contains("Path tracing") == true)
            #expect(snapshot.memoryBytes == 0)
            let views = room.scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SceneDistanceField3DViews.self)
            #expect(views?.activeViews.isEmpty == true)
        }

        @Test("A camera without its own environment follows the project default")
        func projectDefaultWithoutEnvironment() async throws {
            let room = try await Self.room()
            room.scene.camera.components.remove(Environment3D.self)
            room.scene.app.insertResource(GlobalIlluminationProjectDefault3D(method: .dynamic))
            for _ in 0..<4 {
                try await room.scene.app.update()
            }
            let snapshot = try #require(room.snapshot)
            #expect(snapshot.requested == .projectDefault && snapshot.active == .dynamic)
        }

        @Test("GPU time is reported for every frame and measuring it keeps the lighting")
        func gpuTime() async throws {
            let room = try await Self.room()
            let open = try await room.render(frames: 4)
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            let world = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
            let metrics = Render3DPerformanceMetrics(warmupSamples: 0)
            world.insertResource(metrics)
            let measured = try await room.render(frames: 10)
            let sample = try #require(metrics.samples.first { $0.pass == "globalIllumination" })
            #expect(sample.count >= 5 && sample.averageMilliseconds > 0)
            #expect(Self.brightest(measured) <= Self.light(open, Self.wallPixel) * 0.05)
        }

        @Test("The distance field view shows occluding surfaces and leaves out opted out geometry")
        func distanceFieldView() async throws {
            let room = try await Self.room()
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .distanceField }
            let all = try await room.render(frames: 4)
            try Self.save(all, "gi-room-field")
            let ceiling = all.getPixel(x: Self.ceilingPixel.x, y: Self.ceilingPixel.y)
            #expect(ceiling.red > 0.2 && abs(ceiling.red - ceiling.blue) < 0.05)

            room.ceiling.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false)
            let without = try await room.settle()
            try Self.save(without, "gi-room-field-opted-out")
            let hole = without.getPixel(x: Self.ceilingPixel.x, y: Self.ceilingPixel.y)
            #expect(hole.red < 0.05 && hole.blue > 0.1)
        }

        @Test("The sky visibility view is dark in a closed room and bright where the sky reaches")
        func skyVisibilityView() async throws {
            let room = try await Self.room()
            // A tinted room, so that the gray view cannot be mistaken for the lit surfaces.
            room.material.baseColorFactor = [1, 0.25, 0.25, 1]
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
            let closed = try await room.render(frames: 4)
            try Self.save(closed, "gi-room-visibility")
            #expect(closed.getPixel(x: Self.wallPixel.x, y: Self.wallPixel.y).green < 0.15)

            room.nearWall.components[Transform.self] = Transform(position: [0, 0, -40])
            room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
            let opened = try await room.settle()
            try Self.save(opened, "gi-room-visibility-opened")
            let floor = opened.getPixel(x: Self.floorPixel.x, y: Self.floorPixel.y)
            #expect(floor.green > 0.3 && abs(floor.red - floor.green) < 0.01)
            #expect(opened.getPixel(x: Self.ceilingPixel.x, y: Self.ceilingPixel.y).green > 0.95)
        }

        /// The room with a one metre wide opening in its ceiling across the whole width, from z = 0 to z = 1.
        static func skylightRoom() async throws -> Room {
            let room = try await Self.room()
            room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
            // Two slabs leave an opening from z = 0 to z = 1 across the room.
            for (name, depth, center) in [("Ceiling before", Float(2.3), Float(-1.15)), ("Ceiling after", Float(1.3), Float(1.65))] {
                let mesh = Mesh.generateCube(size: [4.6, 0.3, depth], renderDevice: room.scene.device)
                room.scene.app.main.spawn(name) {
                    Mesh3DComponent(mesh: mesh, materials: [room.material])
                    Transform(position: [0, 1.65, center])
                }
            }
            return room
        }

        @Test("Surfaces that see an opening receive sky light in proportion to the sky they see")
        func skylight() async throws {
            let room = try await Self.skylightRoom()
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
            let view = try await room.render(frames: 4)
            try Self.save(view, "gi-room-skylight")
            // Cosine-weighted shares of the sky seen through the opening, computed from the geometry:
            // two floor points, two points of the far wall and one of a side wall.
            let references: [(x: Int, y: Int, share: Float)] = [
                (320, 411, 0.076), (320, 446, 0.09), (320, 240, 0.061), (320, 338, 0.037), (46, 309, 0.049)
            ]
            for reference in references {
                let seen = Self.average(view, x: reference.x, y: reference.y)
                #expect(seen >= reference.share * 0.5 && seen <= reference.share * 2, "\(reference): \(seen)")
            }
            // The estimate is free of visible grain.
            let row = (200...440).map { Self.average(view, x: $0, y: 411, radius: 0) }
            #expect(Self.largestStep(row) <= 0.03)
        }

        @Test("An open wall with a coarse mesh field does not occlude its own sky")
        func coarseOpenReceiver() async throws {
            let room = try await Self.room()
            for entity in room.shell {
                entity.components[Transform.self] = Transform(position: [0, 80, 0])
            }
            // The open mesh has 26 cm cells, while the near clipmap samples every 10 cm.
            // Its two central distance samples straddle the wall and both encode zero.
            var wall = MeshDescriptor(name: "Open wall")
            wall[MeshDescriptor.positions] = MeshBuffer<Vector3>([
                [-7.67, -2, 0], [7.67, -2, 0], [-7.67, 2, 0], [7.67, 2, 0]
            ])
            wall[MeshDescriptor.normals] = MeshBuffer<Vector3>(Array(repeating: [0, 0, -1], count: 4))
            wall[MeshDescriptor.textureCoordinates] = MeshBuffer<Vector2>([[0, 1], [1, 1], [0, 0], [1, 0]])
            wall.indicies = [0, 2, 1, 2, 3, 1]
            let mesh = Mesh.generate(from: [wall], renderDevice: room.scene.device)
            room.scene.app.main.spawn("Open wall") {
                Mesh3DComponent(mesh: mesh, materials: [room.material])
                Transform(position: [0, 0, 2])
            }
            // The sky debug view is also bright where the prepass drew nothing.
            // Verify that the entire measurement lies on the front of the wall.
            let normals = try await room.scene.render(.normals, frames: 2)
            for y in (Self.wallPixel.y - 4)...(Self.wallPixel.y + 4) {
                for x in (Self.wallPixel.x - 4)...(Self.wallPixel.x + 4) {
                    let sample = normals.getPixel(x: x, y: y)
                    try #require(sample.green > 0.3 && sample.blue < 0.1)
                }
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
            let view = try await room.render(frames: 4)
            let visibility = Self.average(view, x: Self.wallPixel.x, y: Self.wallPixel.y)
            #expect(visibility > 0.6, "Open wall self-occlusion, sky visibility \(visibility)")
        }

        @Test("The underside of a ball on a thin floor does not see the sky")
        func ballOnThinFloor() async throws {
            // A wide ground slab, 0.2 m thick, as the yard of a level: its mesh field is coarse, and the trace
            // steps two voxels off a surface.
            let room = try await Self.room()
            for entity in room.shell {
                entity.components[Transform.self] = Transform(position: [0, 80, 0])
            }
            let ground = Mesh.generateCube(size: [60, 0.2, 60], renderDevice: room.scene.device)
            room.scene.app.main.spawn("Ground") {
                Mesh3DComponent(mesh: ground, materials: [room.material])
                Transform(position: [0, -1.6, 0])
            }
            let ball = Mesh.generateSphere(radius: 0.8, renderDevice: room.scene.device)
            room.scene.app.main.spawn("Ball") {
                Mesh3DComponent(mesh: ball, materials: [room.material])
                Transform(position: [0, -0.7, 5.5])
            }
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
            let view = try await room.render(frames: 4)
            try Self.save(view, "gi-ball-on-thin-floor")
            // The lower half of the ball faces the ground, which hides the sky from it. The trace used to start two
            // voxels out, below the ground, and saw the sky through it: a bright edge under a dark band. The window
            // holds the lowest rows of the ball only: the ground right at the contact takes the light of screen probes
            // a tile away (specification 014, decided by the human on 2026-12-08), which the article documents.
            var brightest: Float = 0
            for y in 306...312 {
                for x in 314...326 {
                    brightest = max(brightest, view.getPixel(x: x, y: y).green)
                }
            }
            #expect(brightest <= 0.2, "\(brightest)")
        }

        static func brightest(_ image: Image) -> Float {
            var result: Float = 0
            for y in 0..<image.height {
                for x in 0..<image.width {
                    result = max(result, light(image, (x, y)))
                }
            }
            return result
        }

        /// The mean stored value around a pixel, which the sky visibility view writes without encoding.
        static func average(_ image: Image, x: Int, y: Int, radius: Int = 4) -> Float {
            var sum: Float = 0
            for row in (y - radius)...(y + radius) {
                for column in (x - radius)...(x + radius) {
                    sum += image.getPixel(x: column, y: row).green
                }
            }
            return sum / Float((radius * 2 + 1) * (radius * 2 + 1))
        }

        /// The largest change between pixels four apart.
        static func largestStep(_ values: [Float]) -> Float {
            zip(values, values.dropFirst(4)).map { abs($0 - $1) }.max() ?? 0
        }

        static func brightestRow(_ image: Image, x: Int, from: Int, to: Int) -> Int? {
            (from..<to).max { image.getPixel(x: x, y: $0).green < image.getPixel(x: x, y: $1).green }
        }
    }
}
#endif
