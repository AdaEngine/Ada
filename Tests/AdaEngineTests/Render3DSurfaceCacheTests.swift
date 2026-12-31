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
    /// Specification 013: sun shadows from the scene field, the surface cache and the light it carries.
    @Suite("Dynamic global illumination: surface cache", .enabled(if: GoldenFrame.isEnabled))
    @MainActor
    struct SurfaceCache {
        typealias Room = DynamicGlobalIllumination.Room

        /// Floor and lower walls of the room as the camera sees them.
        private static let region = (columns: stride(from: 120, to: 520, by: 8), rows: stride(from: 330, to: 470, by: 8))

        private static func average(_ image: Image) -> Float {
            var sum: Float = 0
            var count: Float = 0
            for row in region.rows {
                for column in region.columns {
                    sum += DynamicGlobalIllumination.light(image, (column, row))
                    count += 1
                }
            }
            return sum / count
        }

        private static func setSun(_ room: Room, intensity: Float, castsShadows: Bool = false) throws {
            var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
            light.intensity = intensity
            light.castShadows = castsShadows
            room.scene.sun.components[DirectionalLightComponent.self] = light
            // An almost vertical sun, so that the walls shade none of the floor when the roof is open and any dimming is the field's error.
            room.scene.sun.components[Transform.self] = Transform(rotation: Quat.euler([0.3, 1.55, 0]))
        }

        /// The brightness that the sun adds to the room, with the method as given.
        private static func sunLight(_ room: Room, method: GlobalIlluminationMethod3D, castsShadows: Bool = false, frames: Int = 30) async throws -> Float {
            try room.setMethod(method)
            try setSun(room, intensity: 0, castsShadows: castsShadows)
            _ = try await room.settle()
            let dark = try await room.render(frames: frames)
            try setSun(room, intensity: 3, castsShadows: castsShadows)
            let lit = try await room.render(frames: frames)
            return average(lit) - average(dark)
        }

        private static func openRoom() async throws -> Room {
            let room = try await DynamicGlobalIllumination.room()
            room.ceiling.components[Transform.self] = Transform(position: [200, 0, 0])
            return room
        }

        @Test("A closed room under the sun receives at most 5% of the light of an open one")
        func closedRoomStaysDark() async throws {
            let open = try await Self.sunLight(try await Self.openRoom(), method: .dynamic)
            #expect(open > 0.05, "The open room must be lit by the sun: \(open)")
            let closed = try await Self.sunLight(try await DynamicGlobalIllumination.room(), method: .dynamic)
            #expect(closed <= open * 0.05, "closed \(closed) open \(open)")
        }

        @Test("A closed room stays dark under a second directional light as well")
        func closedRoomStaysDarkUnderEveryDirectionalLight() async throws {
            // Two lights from the same direction: whichever the image takes as its sun, the other is an additional light.
            func light(_ room: Room) async throws -> Float {
                let second = room.scene.app.main.spawn("Second sun") {
                    DirectionalLightComponent(intensity: 0, castShadows: false)
                    Transform(rotation: Quat.euler([0.3, 1.55, 0]))
                }
                try room.setMethod(.dynamic)
                try Self.setSun(room, intensity: 0)
                _ = try await room.settle()
                let dark = try await room.render(frames: 30)
                try Self.setSun(room, intensity: 1.5)
                var component = try #require(second.components[DirectionalLightComponent.self])
                component.intensity = 1.5
                second.components[DirectionalLightComponent.self] = component
                let lit = try await room.render(frames: 30)
                try DynamicGlobalIllumination.save(lit, "gi-two-suns")
                #expect(room.snapshot?.sunShadowed == 2, "Both lights receive the visibility of the field.")
                return Self.average(lit) - Self.average(dark)
            }
            let open = try await light(try await Self.openRoom())
            #expect(open > 0.05, "The open room must be lit by both lights: \(open)")
            let closed = try await light(try await DynamicGlobalIllumination.room())
            #expect(closed <= open * 0.05, "closed \(closed) open \(open)")
        }

        @Test("Light that nothing blocks is not dimmed by the field")
        func openRoomKeepsItsLight() async throws {
            let off = try await Self.sunLight(try await Self.openRoom(), method: .off)
            let dynamic = try await Self.sunLight(try await Self.openRoom(), method: .dynamic)
            #expect(off > 0.05, "off \(off)")
            #expect(dynamic >= off * 0.9, "off \(off) dynamic \(dynamic)")
        }

        @Test("Removing the roof lets a sun patch appear within 30 frames")
        func removingTheRoofLightsTheRoom() async throws {
            let room = try await DynamicGlobalIllumination.room()
            // Start the sun only once the roof exists in the distance field. Otherwise the
            // white walls can retain light from the partly built room in the closed sample.
            try Self.darken(room)
            _ = try await room.settle()
            let field = try #require(room.snapshot)
            try #require(field.representedMeshes > 0 && field.pendingMeshes == 0 && field.excludedMeshes == 0)
            try Self.setSun(room, intensity: 3)
            let before = try await room.render(frames: 34)
            let closed = Self.average(before)
            room.ceiling.components[Transform.self] = Transform(position: [200, 0, 0])
            let after = try await room.render(frames: 30)
            let opened = Self.average(after)
            try DynamicGlobalIllumination.save(before, "gi-sun-roof-closed")
            try DynamicGlobalIllumination.save(after, "gi-sun-roof-removed")
            #expect(opened - closed > 0.05, "Removing the roof must visibly light the floor")
            #expect(opened >= closed * 3, "closed \(closed) opened \(opened)")
        }

        @Test("Closing the roof takes the sun patch away within ten frames")
        func closingTheRoofDarkensTheRoom() async throws {
            let room = try await DynamicGlobalIllumination.room()
            let roof = try #require(room.ceiling.components[Transform.self])
            // Only the sun: light that the white walls trade among themselves stays in a closed room.
            Self.silenceBounces(room)
            try room.setMethod(.dynamic)
            try Self.setSun(room, intensity: 3)
            _ = try await room.settle()
            let closed = Self.average(try await room.render(frames: 4))
            room.ceiling.components[Transform.self] = Transform(position: [200, 0, 0])
            let opened = Self.average(try await room.render(frames: 30))
            room.ceiling.components[Transform.self] = roof
            let covered = Self.average(try await room.render(frames: 10))
            #expect(opened >= closed * 3, "closed \(closed) opened \(opened)")
            // The sun visibility of earlier frames must not keep the covered floor lit.
            #expect(covered - closed <= (opened - closed) * 0.1, "closed \(closed) opened \(opened) covered \(covered)")
        }

        @Test("A light with shadow maps takes the smaller of the map and the field")
        func shadowMapAndFieldCombine() async throws {
            let open = try await Self.sunLight(try await Self.openRoom(), method: .dynamic, castsShadows: true)
            let closed = try await Self.sunLight(try await DynamicGlobalIllumination.room(), method: .dynamic, castsShadows: true)
            #expect(open > 0.05, "open \(open)")
            #expect(closed <= open * 0.05, "closed \(closed) open \(open)")
        }

        @Test("An opted-out occluder lets the sun through")
        func optedOutOccluderIsTransparentToTheSun() async throws {
            let open = try await Self.sunLight(try await Self.openRoom(), method: .dynamic)
            let room = try await DynamicGlobalIllumination.room()
            room.ceiling.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false)
            let passes = try await Self.sunLight(room, method: .dynamic)
            #expect(passes >= open * 0.8, "passes \(passes) open \(open)")
        }

        // MARK: Bounced light (specification 013, user stories 2 and 3)

        private typealias Pixel = (x: Int, y: Int)

        private static func linear(_ value: Float) -> Float {
            value <= 0.04045 ? value / 12.92 : Foundation.pow((value + 0.055) / 1.055, 2.4)
        }

        /// Linear colour averaged over a 9 x 9 patch.
        private static func colour(_ image: Image, _ centre: Pixel) -> Vector3 {
            var sum = Vector3.zero
            for y in -4...4 {
                for x in -4...4 {
                    let pixel = image.getPixel(x: centre.x + x, y: centre.y + y)
                    sum += Vector3(linear(pixel.red), linear(pixel.green), linear(pixel.blue))
                }
            }
            return sum / 81
        }

        private static func green(_ image: Image, _ centre: Pixel) -> Float {
            colour(image, centre).y
        }

        /// Turns the sun off so that only the lights of the test and the light they bounce are left.
        private static func darken(_ room: Room, method: GlobalIlluminationMethod3D = .dynamic) throws {
            try room.setMethod(method)
            try setSun(room, intensity: 0)
        }

        /// Makes the surfaces of the room block light without lighting their neighbours.
        private static func silenceBounces(_ room: Room) {
            for entity in room.shell {
                entity.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: true, contributesLight: false)
            }
        }

        private static func aim(_ direction: Vector3) -> Quat {
            let forward = Vector3(0, 0, 1)
            let axis = forward.cross(direction)
            guard axis.squaredLength > 1.0e-8 else {
                return direction.z > 0 ? Quat.identity : Quat(axis: .up, angle: .pi)
            }
            return Quat(axis: axis.normalized, angle: Math.acos(min(max(forward.dot(direction), -1), 1)))
        }

        @discardableResult
        private static func spot(_ room: Room, at position: Vector3, toward direction: Vector3, intensity: Float = 12) -> Entity {
            room.scene.app.main.spawn {
                SpotLightComponent(intensity: intensity, castShadows: false, range: 8, innerConeAngle: 12, outerConeAngle: 22)
                Transform(rotation: aim(direction.normalized), position: position)
            }
        }

        /// The ceiling, high in the image, and the floor next to the camera.
        private static let ceilingSpot: Pixel = (x: 320, y: 24)
        private static let farWallSpot: Pixel = (x: 320, y: 200)

        /// A room whose ceiling leaves a strip open along one wall, so that the almost vertical sun lights a patch of
        /// the floor while the middle of the ceiling stays covered. The sky is black, so that the sun is the only
        /// light; it is off until the test turns it on.
        private static func windowRoom(_ method: GlobalIlluminationMethod3D) async throws -> Room {
            let room = try await DynamicGlobalIllumination.room()
            let black = BakedLighting.texture(width: 2, height: 2) { _, _ in [0, 0, 0, 1] }
            try room.scene.configure {
                $0.imageBasedLighting = .init(asset: AssetHandle(ImageBasedLighting3D(irradiance: black, specular: black, brdf: black, specularLevels: 2)))
            }
            room.ceiling.components[Transform.self] = Transform(position: [1.5, 1.65, 0])
            try room.setMethod(method)
            try setSun(room, intensity: 0)
            _ = try await room.settle()
            return room
        }

        @Test("A sun patch on the floor brightens the ceiling that the sun cannot reach, rising steadily to a stable value")
        func floorPatchLightsTheCeiling() async throws {
            let room = try await Self.windowRoom(.dynamic)
            let dark = Self.green(try await room.render(frames: 4), Self.ceilingSpot)
            try Self.setSun(room, intensity: 3)
            var samples: [Float] = []
            var last = try await room.render(frames: 1)
            for _ in 0..<20 {
                last = try await room.render(frames: 6)
                samples.append(Self.green(last, Self.ceilingSpot))
            }
            try DynamicGlobalIllumination.save(last, "gi-bounce-ceiling")

            let off = try await Self.windowRoom(.off)
            try Self.setSun(off, intensity: 3)
            let without = Self.green(try await off.render(frames: 30), Self.ceilingSpot)
            let settled = try #require(samples.last)
            #expect(settled > without * 1.2 && settled > dark + 0.005, "dark \(dark) with \(settled) off \(without)")
            // The light rises from the moment the sun comes in; later samples never fall by more than noise.
            for (before, after) in zip(samples, samples.dropFirst()) {
                #expect(after >= before * 0.98, "\(samples)")
            }
            #expect(abs(samples[19] - samples[18]) <= samples[19] * 0.05, "\(samples)")
        }

        @Test("A red wall tints a white wall next to it")
        func redWallBleeds() async throws {
            // The light shines on the red wall only; the white far wall next to it is reached by bounced light.
            func redRoom(_ method: GlobalIlluminationMethod3D) async throws -> DynamicGlobalIllumination.Room {
                let room = try await DynamicGlobalIllumination.room()
                let red = PBRMaterial()
                red.baseColorFactor = [0.9, 0.05, 0.05, 1]
                red.metallicFactor = 0
                red.roughnessFactor = 1
                var component = try #require(room.leftWall.components[Mesh3DComponent.self])
                component.materials = [red]
                room.leftWall.components[Mesh3DComponent.self] = component
                Self.spot(room, at: [-1.0, 0.2, -1.0], toward: [1, 0, 0.3])
                try Self.darken(room, method: method)
                return room
            }
            func ratios(_ image: Image) -> [Float] {
                [Self.colour(image, (x: 480, y: 240)), Self.colour(image, (x: 160, y: 240)), Self.colour(image, (x: 320, y: 200))]
                    .map { $0.x / max($0.y, 1.0e-6) }
            }
            let room = try await redRoom(.dynamic)
            _ = try await room.settle()
            let image = try await room.render(frames: 60)
            try DynamicGlobalIllumination.save(image, "gi-bounce-red-wall")
            #expect(ratios(image).max() ?? 0 >= 1.15, "\(ratios(image))")

            // The same room without the method: the white surfaces stay white.
            let off = try await redRoom(.off)
            let offImage = try await off.render(frames: 6)
            try DynamicGlobalIllumination.save(offImage, "gi-bounce-red-wall-off")
            #expect(ratios(offImage).allSatisfy { abs($0 - 1) < 0.02 }, "\(ratios(offImage))")
        }

        @Test("Indirect light in a closed room does not grow without bound")
        func indirectLightConverges() async throws {
            let room = try await DynamicGlobalIllumination.room()
            Self.spot(room, at: [0, 1.4, 0.5], toward: [0, -1, 0], intensity: 40)
            try Self.darken(room)
            _ = try await room.settle()
            _ = try await room.render(frames: 120)
            var previous = Self.green(try await room.render(frames: 1), Self.ceilingSpot)
            for _ in 0..<6 {
                let next = Self.green(try await room.render(frames: 1), Self.ceilingSpot)
                #expect(abs(next - previous) <= max(previous, 0.002) * 0.02, "previous \(previous) next \(next)")
                previous = next
            }
            #expect(previous.isFinite && previous < 4)
        }

        @Test("The bounced light follows a point light that moves")
        func movingPointLight() async throws {
            let room = try await DynamicGlobalIllumination.room()
            let light = room.scene.app.main.spawn {
                PointLightComponent(intensity: 1.5, castShadows: false, range: 8)
                Transform(position: [1.5, 0, 1.5])
            }
            try Self.darken(room)
            // This linear room has no tone mapper. Keep both patches below white in the 8-bit readback.
            try room.scene.configure { $0.postProcess.exposureEV = -2 }
            _ = try await room.settle()
            let before = try await room.render(frames: 30)
            light.components[Transform.self] = Transform(position: [-1.5, 0, 1.5])
            let after = try await room.render(frames: 30)
            try DynamicGlobalIllumination.save(after, "gi-bounce-moved-light")
            let left: Pixel = (x: 120, y: 240)
            let right: Pixel = (x: 520, y: 240)
            for image in [before, after] {
                for patch in [left, right] {
                    var peak: Float = 0
                    for y in -4...4 {
                        for x in -4...4 {
                            peak = max(peak, image.getPixel(x: patch.x + x, y: patch.y + y).green)
                        }
                    }
                    #expect(peak < 1, "The light balance is not measurable when the sample clips.")
                }
            }
            let beforeBalance = Self.green(before, left) / max(Self.green(before, right), 1.0e-6)
            let afterBalance = Self.green(after, left) / max(Self.green(after, right), 1.0e-6)
            #expect(min(beforeBalance, afterBalance) < 1 && max(beforeBalance, afterBalance) > 1)
            #expect(afterBalance >= beforeBalance * 2 || beforeBalance >= afterBalance * 2, "before \(beforeBalance) after \(afterBalance)")
        }

        @Test("Light that the sun lit follows the sun when it is turned off")
        func sunPatchFollowsTheSun() async throws {
            let room = try await Self.openRoom()
            try room.setMethod(.dynamic)
            try Self.setSun(room, intensity: 3)
            _ = try await room.settle()
            // The sky still lights the open room; the baseline is what it looks like without the sun.
            try Self.setSun(room, intensity: 0)
            let baseline = Self.average(try await room.render(frames: 30))
            try Self.setSun(room, intensity: 3)
            let lit = Self.average(try await room.render(frames: 30))
            try Self.setSun(room, intensity: 0)
            let dark = Self.average(try await room.render(frames: 60))
            #expect(lit > baseline + 0.05, "baseline \(baseline) lit \(lit)")
            #expect(dark <= baseline + (lit - baseline) * 0.1, "baseline \(baseline) lit \(lit) dark \(dark)")
        }

        @Test("The bounced light follows a moving point light while far more bricks are occupied than one frame refreshes")
        func movingPointLightUnderLoad() async throws {
            let room = try await DynamicGlobalIllumination.room()
            // Slabs around the room fill the field, so that a round-robin refresh alone would take many frames.
            for index in 0..<48 {
                let angle = Float(index) / 48 * 2 * .pi
                let radius: Float = 4 + Float(index % 4) * 1.5
                room.scene.app.main.spawn("Slab \(index)") {
                    Mesh3DComponent(mesh: Mesh.generateCube(size: [1.2, 6, 1.2], renderDevice: room.scene.device), materials: [room.material])
                    Transform(position: [Foundation.cos(angle) * radius, 0, Foundation.sin(angle) * radius])
                }
            }
            let light = room.scene.app.main.spawn {
                PointLightComponent(intensity: 1.5, castShadows: false, range: 8)
                Transform(position: [1.5, 0, 1.5])
            }
            try Self.darken(room)
            _ = try await room.settle()
            _ = try await room.render(frames: 60)
            let resources = room.scene.app.getSubworldBuilder(by: .renderWorld)?.getResource(SurfaceCacheResources3D.self)
            let occupied = try #require(resources?.occupiedBricks(view: room.scene.camera.id))
            #expect(occupied > 1_000, "occupied \(occupied)")
            try room.scene.configure { $0.globalIlluminationDebugView = .surfaceLight }
            let left: Pixel = (x: 120, y: 240)
            let right: Pixel = (x: 520, y: 240)
            let before = try await room.render(frames: 1)
            light.components[Transform.self] = Transform(position: [-1.5, 0, 1.5])
            let after = try await room.render(frames: 30)
            try DynamicGlobalIllumination.save(after, "gi-bounce-moved-light-load")
            // The side the light left darkens, and the side it reached brightens, within the 30 frames of US3/AC2.
            let (lit, unlit) = Self.green(before, left) > Self.green(before, right) ? (left, right) : (right, left)
            let report = "before \(Self.green(before, lit)) \(Self.green(before, unlit)) after \(Self.green(after, lit)) \(Self.green(after, unlit))"
            #expect(Self.green(after, lit) <= Self.green(before, lit) * 0.5, "\(report)")
            #expect(Self.green(after, unlit) >= Self.green(before, unlit) * 2, "\(report)")
        }

        @Test("An emissive panel lights its surroundings and the light falls off with distance")
        func emissivePanel() async throws {
            let room = try await DynamicGlobalIllumination.room()
            let glow = PBRMaterial()
            glow.baseColorFactor = [0.1, 0.1, 0.1, 1]
            glow.emissiveFactor = [1, 1, 1]
            glow.emissiveStrength = 1.2
            let panel = room.scene.app.main.spawn("Panel") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [1.2, 0.1, 1.2], renderDevice: room.scene.device), materials: [glow])
                Transform(position: [0, 1.3, 1.5])
            }
            try Self.darken(room)
            _ = try await room.settle()
            let image = try await room.render(frames: 60)
            try DynamicGlobalIllumination.save(image, "gi-emissive-panel")
            // The wall just below the panel, and the floor next to the camera.
            let near = Self.green(image, (x: 320, y: 130))
            let far = Self.green(image, (x: 320, y: 450))
            #expect(near > 0.003, "near \(near)")
            #expect(near > far * 1.3, "near \(near) far \(far)")
            _ = panel
        }

        @Test("An emissive mesh that leaves the field takes its light with it")
        func emissiveMeshLeavesTheRange() async throws {
            let room = try await DynamicGlobalIllumination.room()
            // Walls that take half of the light, so that nothing keeps circulating after the emitter is gone.
            room.material.baseColorFactor = [0.5, 0.5, 0.5, 1]
            let glow = PBRMaterial()
            glow.baseColorFactor = [0.1, 0.1, 0.1, 1]
            glow.emissiveFactor = [1, 1, 1]
            glow.emissiveStrength = 1.2
            let panel = room.scene.app.main.spawn("Panel") {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [1.2, 0.1, 1.2], renderDevice: room.scene.device), materials: [glow])
                Transform(position: [0, 1.3, 1.5])
            }
            try Self.darken(room)
            _ = try await room.settle()
            let lit = Self.green(try await room.render(frames: 60), (x: 320, y: 130))
            panel.components[Transform.self] = Transform(position: [0, 1.3, 900])
            let gone = Self.green(try await room.render(frames: 60), (x: 320, y: 130))
            #expect(lit > 0.003, "lit \(lit)")
            #expect(gone <= lit * 0.1, "lit \(lit) gone \(gone)")
        }

        @Test("An emissive panel that lights its neighbours without occluding lights them, and one that does neither does not")
        func lightOnlyPanelLightsItsSurroundings() async throws {
            func wall(_ occluder: GlobalIlluminationOccluder3D) async throws -> (near: Float, far: Float) {
                let room = try await DynamicGlobalIllumination.room()
                let glow = PBRMaterial()
                glow.baseColorFactor = [0.1, 0.1, 0.1, 1]
                glow.emissiveFactor = [1, 1, 1]
                glow.emissiveStrength = 1.2
                room.scene.app.main.spawn("Panel") {
                    Mesh3DComponent(mesh: Mesh.generateCube(size: [1.2, 0.1, 1.2], renderDevice: room.scene.device), materials: [glow])
                    Transform(position: [0, 1.3, 1.5])
                    occluder
                }
                try Self.darken(room)
                _ = try await room.settle()
                let image = try await room.render(frames: 60)
                try DynamicGlobalIllumination.save(image, occluder.contributesLight ? "gi-light-only-panel" : "gi-transparent-panel")
                return (Self.green(image, (x: 320, y: 130)), Self.green(image, (x: 320, y: 450)))
            }
            let lit = try await wall(GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true))
            let none = try await wall(GlobalIlluminationOccluder3D(isOccluder: false))
            #expect(lit.near > 0.003, "near \(lit.near)")
            #expect(lit.near > lit.far * 1.3, "near \(lit.near) far \(lit.far)")
            #expect(none.near <= lit.near * 0.2, "lit \(lit.near) none \(none.near)")
        }

        @Test("A large partition that lights its neighbours without occluding adds the light it reflects and no bounce of its own")
        func lightOnlyPartitionAddsNoEnergy() async throws {
            /// The bounced light on the lower part of the far wall after 120 frames.
            func farWall(_ occluder: GlobalIlluminationOccluder3D) async throws -> Float {
                let room = try await DynamicGlobalIllumination.room()
                let pale = PBRMaterial()
                pale.baseColorFactor = [0.9, 0.9, 0.9, 1]
                pale.metallicFactor = 0
                pale.roughnessFactor = 1
                room.scene.app.main.spawn("Partition") {
                    Mesh3DComponent(mesh: Mesh.generateCube(size: [4, 0.1, 4], renderDevice: room.scene.device), materials: [pale])
                    Transform(position: [0, 1.0, 0])
                    occluder
                }
                Self.spot(room, at: [0, 1.4, 0.5], toward: [0, -1, 0])
                try Self.darken(room)
                _ = try await room.settle()
                let image = try await room.render(frames: 120)
                try DynamicGlobalIllumination.save(image, occluder.contributesLight ? "gi-light-only-partition" : "gi-no-partition")
                return Self.green(image, (x: 320, y: 300))
            }
            let lightOnly = try await farWall(GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true))
            let absent = try await farWall(GlobalIlluminationOccluder3D(isOccluder: false))
            #expect(absent > 0.003, "absent \(absent)")
            // The partition adds the light its upper face reflects. Rays pass it and take what lies behind it as well, so
            // a bounce of its own made the light between it and the white room grow with every refresh, to four times.
            #expect(lightOnly <= absent * 1.5, "light-only \(lightOnly) absent \(absent)")
        }

        @Test("Where a light-only panel lies flat on a wall, the cache voxels it colours gather no bounced light")
        func lightOnlyPanelOnAWallGathersNoBounce() async throws {
            /// The light the cache stores on the far wall where the panel lies, and beside it.
            func stored(panel: Bool) async throws -> (covered: Float, beside: Float) {
                let room = try await DynamicGlobalIllumination.room()
                try room.synchronizeMeshFields(extraMeshes: 1)
                if panel {
                    let pale = PBRMaterial()
                    pale.baseColorFactor = [0.9, 0.9, 0.9, 1]
                    pale.metallicFactor = 0
                    pale.roughnessFactor = 1
                    room.scene.app.main.spawn("Panel") {
                        Mesh3DComponent(mesh: Mesh.generateCube(size: [1.6, 1.6, 0.05], renderDevice: room.scene.device), materials: [pale])
                        Transform(position: [0, 0.3, 1.975])
                        GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
                    }
                }
                Self.spot(room, at: [0, 1.4, -0.5], toward: [0, -1, 0])
                try Self.darken(room)
                _ = try await room.settle()
                _ = try await room.render(frames: 60)
                try room.scene.configure { $0.globalIlluminationDebugView = .surfaceLight }
                let image = try await room.render(frames: 4)
                try DynamicGlobalIllumination.save(image, panel ? "gi-panel-on-wall" : "gi-wall-without-panel")
                return (Self.green(image, Self.farWallSpot), Self.green(image, (x: 120, y: 200)))
            }
            let bare = try await stored(panel: false)
            let covered = try await stored(panel: true)
            #expect(bare.covered > 0.005, "bare \(bare)")
            // The spot lights only the floor, so the panel has no direct light; without a bounce of its own the voxels
            // it colours store almost nothing, while the wall beside it keeps its bounced light.
            #expect(covered.covered <= bare.covered * 0.25, "covered \(covered) bare \(bare)")
            #expect(covered.beside >= bare.beside * 0.7, "covered \(covered) bare \(bare)")
        }

        @Test("A roof that lights its neighbours without occluding lets the sun through")
        func lightOnlyRoofLetsTheSunThrough() async throws {
            let open = try await Self.sunLight(try await Self.openRoom(), method: .dynamic)
            let room = try await DynamicGlobalIllumination.room()
            room.ceiling.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
            let passes = try await Self.sunLight(room, method: .dynamic)
            #expect(passes >= open * 0.8, "passes \(passes) open \(open)")
        }

        // MARK: Debug views (specification 013, user story 5)

        @Test("The surface colour view shows the cached colour and leaves opted-out geometry out")
        func surfaceColorView() async throws {
            let room = try await DynamicGlobalIllumination.room()
            room.material.baseColorFactor = [0.9, 0.2, 0.2, 1]
            room.floor.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: true, contributesLight: false)
            try Self.darken(room)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .surfaceColor }
            let image = try await room.render(frames: 4)
            try DynamicGlobalIllumination.save(image, "gi-view-surface-color")
            let wall = Self.colour(image, Self.farWallSpot)
            #expect(wall.x > 0.5 && wall.x > wall.y * 3, "\(wall)")
            // The floor blocks light but takes no part in the cache, so the view shows it as empty.
            let floor = Self.colour(image, (x: 320, y: 450))
            #expect(floor.x < 0.05 && floor.z > floor.x, "\(floor)")
            #expect(try #require(room.snapshot).cachedVoxels > 0)
        }

        @Test("The surface light view shows the light stored in the cache")
        func surfaceLightView() async throws {
            let room = try await DynamicGlobalIllumination.room()
            Self.spot(room, at: [0, 1.4, 0.5], toward: [0, -1, 0])
            try Self.darken(room)
            _ = try await room.settle()
            _ = try await room.render(frames: 30)
            try room.scene.configure { $0.globalIlluminationDebugView = .surfaceLight }
            let image = try await room.render(frames: 4)
            try DynamicGlobalIllumination.save(image, "gi-view-surface-light")
            let patch = Self.green(image, (x: 320, y: 450))
            let ceiling = Self.green(image, Self.ceilingSpot)
            #expect(patch > ceiling * 2 && patch > 0.05, "patch \(patch) ceiling \(ceiling)")
            let snapshot = try #require(room.snapshot)
            #expect(snapshot.contributingLights == 1 && snapshot.leftOutLights == 0)
            #expect(snapshot.bounces > 0 && snapshot.cacheMemoryBytes > 0)
        }

        @Test("The indirect light view shows the bounced light that reaches the image")
        func indirectLightView() async throws {
            let room = try await DynamicGlobalIllumination.room()
            Self.spot(room, at: [0, 1.4, 0.5], toward: [0, -1, 0])
            try Self.darken(room)
            _ = try await room.settle()
            _ = try await room.render(frames: 30)
            try room.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
            let image = try await room.render(frames: 4)
            try DynamicGlobalIllumination.save(image, "gi-view-indirect")
            #expect(Self.green(image, Self.ceilingSpot) > 0.01)
            let dark = try await DynamicGlobalIllumination.room()
            try Self.darken(dark)
            _ = try await dark.settle()
            try dark.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
            let unlit = try await dark.render(frames: 4)
            #expect(Self.green(unlit, Self.ceilingSpot) < 0.005, "A room without light has no indirect light.")
        }
    }
}
#endif
