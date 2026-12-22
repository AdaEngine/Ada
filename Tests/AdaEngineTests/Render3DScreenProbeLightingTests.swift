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

/// Specification 014, Decision 5 and User Story 4: the sun's field shadow next to its shadow maps, and the environment
/// reflection that the probes dim.
extension Render3DGPUTests.ScreenProbes {
    typealias BakedLighting = Render3DGPUTests.BakedLighting

    /// A box on a wide ground under a black sky, lit by a low sun; the room of the fixtures is moved away.
    static func sunYard(castsShadows: Bool, shadowDistance: Float = 30, boxAt position: Vector3 = [0.4, -1.1, 1.2]) async throws -> Room {
        let room = try await DynamicGlobalIllumination.room()
        for entity in room.shell {
            entity.components[Transform.self] = Transform(position: [0, 80, 0])
        }
        let black = BakedLighting.texture(width: 2, height: 2) { _, _ in [0, 0, 0, 1] }
        try room.scene.configure {
            $0.imageBasedLighting = .init(asset: AssetHandle(ImageBasedLighting3D(irradiance: black, specular: black, brdf: black, specularLevels: 2)))
        }
        room.scene.app.main.spawn("Ground") {
            Mesh3DComponent(mesh: Mesh.generateCube(size: [60, 0.2, 60], renderDevice: room.scene.device), materials: [room.material])
            Transform(position: [0, -1.6, 0])
        }
        room.scene.app.main.spawn("Box") {
            Mesh3DComponent(mesh: Mesh.generateCube(size: [0.8, 0.8, 0.8], renderDevice: room.scene.device), materials: [room.material])
            Transform(position: position)
        }
        var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
        light.intensity = 3
        light.castShadows = castsShadows
        light.shadowDistance = shadowDistance
        room.scene.sun.components[DirectionalLightComponent.self] = light
        // A low sun from the side, so that the box casts a long shadow across the ground in view.
        room.scene.sun.components[Transform.self] = Transform(rotation: Quat.euler([0.7, 0.9, 0]))
        return room
    }

    /// The ground pixels of an image that the shadow covers, and the lit ones, by their light.
    static func shadowRegions(_ image: Image) -> (shadow: [(x: Int, y: Int)], lit: [(x: Int, y: Int)], level: Float) {
        let ground = pixels(stride(from: 8, to: 632, by: 2), stride(from: 300, to: 476, by: 2))
        let values = ground.map { DynamicGlobalIllumination.light(image, $0) }
        let level = values.sorted()[values.count * 9 / 10]
        let shadow = zip(ground, values).filter { $0.1 < level * 0.3 }.map(\.0)
        let lit = zip(ground, values).filter { $0.1 > level * 0.8 }.map(\.0)
        return (shadow, lit, level)
    }

    static func meanLight(_ image: Image, _ pixels: [(x: Int, y: Int)]) -> Float {
        pixels.reduce(0) { $0 + DynamicGlobalIllumination.light(image, $1) } / Float(max(pixels.count, 1))
    }

    // MARK: Decision 5: the shadow map decides where it covers the receiver

    @Test("Decision 5: no soft field fringe surrounds a shadow-map shadow")
    func shadowMapShadowHasNoFieldFringe() async throws {
        let room = try await Self.sunYard(castsShadows: true)
        let off = try await room.render(frames: 4)
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        let dynamic = try await room.render(frames: 30)
        try DynamicGlobalIllumination.save(off, "gi014-sun-map-off")
        try DynamicGlobalIllumination.save(dynamic, "gi014-sun-map-dynamic")
        let regions = Self.shadowRegions(off)
        #expect(regions.shadow.count > 200 && regions.lit.count > 200, "The box casts no usable shadow: \(regions.shadow.count) \(regions.lit.count)")
        // Lit ground within eight pixels of the shadow map's shadow: the field's soft edge reaches about a voxel beyond.
        let shadowSet = Set(regions.shadow.map { $0.y * 1000 + $0.x })
        let fringe = regions.lit.filter { pixel in
            stride(from: -8, through: 8, by: 2).contains { dy in
                stride(from: -8, through: 8, by: 2).contains { dx in shadowSet.contains((pixel.y + dy) * 1000 + pixel.x + dx) }
            }
        }
        #expect(fringe.count > 50, "Too few pixels at the shadow's edge: \(fringe.count)")
        let ratio = Self.meanLight(dynamic, fringe) / Self.meanLight(off, fringe)
        // Lit ground away from the shadow measures what the method adds anyway, such as the box's bounce.
        let far = regions.lit.filter { pixel in !fringe.contains { $0.x == pixel.x && $0.y == pixel.y } }
        let farRatio = Self.meanLight(dynamic, far) / Self.meanLight(off, far)
        // On an RTX 4070 the field's soft edge left the fringe 2.4% darker than the far ground; with the map alone, 0.8%.
        #expect(ratio >= farRatio * 0.985, "The lit ground beside the shadow keeps \(ratio) of its light, the far ground \(farRatio)")
    }

    @Test("Decision 5: beyond the last cascade the field shadows the sun")
    func fieldShadowsBeyondTheLastCascade() async throws {
        let room = try await Self.sunYard(castsShadows: true, shadowDistance: 1)
        // The shadow that a full cascade range would draw marks where the ground is shadowed.
        var reference = try #require(room.scene.sun.components[DirectionalLightComponent.self])
        reference.shadowDistance = 30
        room.scene.sun.components[DirectionalLightComponent.self] = reference
        let mapped = try await room.render(frames: 4)
        reference.shadowDistance = 1
        room.scene.sun.components[DirectionalLightComponent.self] = reference
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        let dynamic = try await room.render(frames: 30)
        try DynamicGlobalIllumination.save(dynamic, "gi014-sun-beyond-cascades")
        let regions = Self.shadowRegions(mapped)
        #expect(regions.shadow.count > 200, "The box casts no usable shadow: \(regions.shadow.count)")
        let shadowed = Self.meanLight(dynamic, regions.shadow)
        let lit = Self.meanLight(dynamic, regions.lit)
        #expect(shadowed <= lit * 0.5, "Beyond the cascades the shadow keeps \(shadowed) against lit \(lit)")
    }

    @Test("Decision 5: the field shadows a sun without shadow maps")
    func fieldShadowsASunWithoutShadowMaps() async throws {
        let room = try await Self.sunYard(castsShadows: true)
        let mapped = try await room.render(frames: 4)
        var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
        light.castShadows = false
        room.scene.sun.components[DirectionalLightComponent.self] = light
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        let dynamic = try await room.render(frames: 30)
        try DynamicGlobalIllumination.save(dynamic, "gi014-sun-without-maps")
        let regions = Self.shadowRegions(mapped)
        #expect(regions.shadow.count > 200, "The box casts no usable shadow: \(regions.shadow.count)")
        let shadowed = Self.meanLight(dynamic, regions.shadow)
        let lit = Self.meanLight(dynamic, regions.lit)
        #expect(shadowed <= lit * 0.5, "Without shadow maps the shadow keeps \(shadowed) against lit \(lit)")
    }

    // MARK: Dimmed environment reflections (FR-309, User Story 4)

    /// The room of the fixtures with a mirror-like floor, a bright environment for reflections and no sun: the floor
    /// shows only the environment's reflection.
    static func glossyRoom() async throws -> Room {
        let room = try await DynamicGlobalIllumination.room()
        let bright = BakedLighting.texture(width: 2, height: 2) { _, _ in [1, 1, 1, 1] }
        let grey = BakedLighting.texture(width: 2, height: 1) { _, _ in [0.8, 0.8, 0.8, 1] }
        try room.scene.configure {
            $0.imageBasedLighting = .init(asset: AssetHandle(ImageBasedLighting3D(irradiance: grey, specular: bright, brdf: bright, specularLevels: 2)))
        }
        let glossy = PBRMaterial()
        glossy.baseColorFactor = .one
        glossy.baseColorTexture = Texture2D(image: Image(width: 1, height: 1, color: .white))
        glossy.metallicFactor = 1
        glossy.roughnessFactor = 0.15
        room.floor.components[Mesh3DComponent.self] = Mesh3DComponent(
            mesh: Mesh.generateCube(size: [4.6, 0.3, 4.6], renderDevice: room.scene.device), materials: [glossy]
        )
        var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
        light.intensity = 0
        room.scene.sun.components[DirectionalLightComponent.self] = light
        return room
    }

    @Test("US4.1: a glossy floor in a closed room reflects at most a tenth of what it reflects in the open")
    func closedRoomDimsTheFloorsReflection() async throws {
        let floor = Self.pixels(stride(from: 200, through: 440, by: 8), stride(from: 420, through: 470, by: 5))
        let closedRoom = try await Self.glossyRoom()
        try closedRoom.setMethod(.dynamic)
        _ = try await closedRoom.settle()
        let closed = try await closedRoom.render(frames: 30)
        // The open case keeps only the floor: walls in front of a floor seen at a glance would fill its reflection.
        let openRoom = try await Self.glossyRoom()
        for entity in openRoom.shell where entity.id != openRoom.floor.id {
            entity.components[Transform.self] = Transform(position: [0, 80, 0])
        }
        try openRoom.setMethod(.dynamic)
        _ = try await openRoom.settle()
        let open = try await openRoom.render(frames: 30)
        try DynamicGlobalIllumination.save(closed, "gi014-glossy-closed")
        try DynamicGlobalIllumination.save(open, "gi014-glossy-open")
        let closedLight = Self.meanLight(closed, floor)
        let openLight = Self.meanLight(open, floor)
        #expect(openLight > 0.1, "The open room's floor reflects too little to measure: \(openLight)")
        #expect(closedLight <= openLight * 0.1, "Closed room \(closedLight), open room \(openLight)")
    }

    @Test("US4.2: with the method off the floor keeps its environment reflection")
    func methodOffKeepsTheReflection() async throws {
        let floor = Self.pixels(stride(from: 200, through: 440, by: 8), stride(from: 420, through: 470, by: 5))
        let room = try await Self.glossyRoom()
        let off = try await room.render(frames: 4)
        room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
        let offOpen = try await room.render(frames: 4)
        // Without the method nothing hides the sky: the closed room's floor reflects as much as the open room's.
        #expect(Self.meanLight(offOpen, floor) > 0.1)
        #expect(Swift.abs(Self.meanLight(off, floor) - Self.meanLight(offOpen, floor)) <= 0.01 * Self.meanLight(offOpen, floor))
        #expect(room.statistics?.snapshots.isEmpty == true)
    }

    // MARK: Temporal upscaling (User Story 5.2)

    @Test("US5.2: with temporal upscaling at render scale 0.75 the checks of Stories 1 to 3 hold")
    func storiesHoldWithTemporalUpscaling() async throws {
        try await DynamicGlobalIllumination.$temporalRenderScale.withValue(0.75) {
            try await DynamicGlobalIllumination().closedRoom()
            try await stillCameraKeepsItsLight()
            try await skyVisibilityIsSmoothAlongARow()
            try await colouredBounceShowsNoCachePatches()
            try await roofChangesSettleWithinSixFrames()
            try await movingBoxLeavesNoShadow()
            try await sphereIndirectLightIsSmooth()
            try await thinColumnDoesNotTakeTheWallsLight()
        }
    }
}
#endif
