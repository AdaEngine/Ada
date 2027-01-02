#if os(macOS) || os(Windows) || os(Linux)
@testable import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaScene
import AdaTransform
import AdaUtils
import Foundation
import Math
import Testing

/// The two halls of the walk-through demo, where the dark corners are examined.
extension Render3DGPUTests.ScreenProbes {
    /// The two halls of the walk-through demo: hall A with a skylight strip, hall B closed, and a wall 0.3 m thick
    /// with a doorway between them. The camera stands in hall B.
    static func halls(yaw: Float, pitch: Float, position: Vector3) async throws -> Room {
        let room = try await DynamicGlobalIllumination.room()
        for entity in room.shell {
            entity.components[Transform.self] = Transform(position: [0, 80, 0])
        }
        func box(_ name: String, _ low: Vector3, _ high: Vector3) {
            room.scene.app.main.spawn(name) {
                Mesh3DComponent(mesh: Mesh.generateCube(size: high - low, renderDevice: room.scene.device), materials: [room.material])
                Transform(position: (low + high) * 0.5)
            }
        }
        box("Ground", [-30, -0.2, -30], [30, 0, 30])
        box("South wall, west", [-8, 0, 0], [-5, 4, 0.3])
        box("South wall, east", [-3.5, 0, 0], [8, 4, 0.3])
        box("Entrance lintel", [-5, 2.5, 0], [-3.5, 4, 0.3])
        box("North wall", [-8, 0, 9.7], [8, 4, 10])
        box("West wall", [-8, 0, 0.3], [-7.7, 4, 9.7])
        box("East wall", [7.7, 0, 0.3], [8, 4, 9.7])
        box("Middle wall, south", [-0.15, 0, 0.3], [0.15, 4, 4.2])
        box("Middle wall, north", [-0.15, 0, 5.8], [0.15, 4, 9.7])
        box("Doorway lintel", [-0.15, 2.4, 4.2], [0.15, 4, 5.8])
        box("Roof A, west", [-8, 4, 0], [-4.5, 4.3, 10])
        box("Roof A, east", [-3, 4, 0], [0, 4.3, 10])
        box("Roof B", [0, 4, 0], [8, 4.3, 10])
        box("Yellow block", [-2.5, 0, 2.5], [-1.5, 1, 3.5])
        box("Column", [3.7, 0, 4.7], [4.3, 4, 5.3])
        // The demo's walking camera: the yaw about y applied after the pitch about x (the Hamilton product).
        place(room, yaw: yaw, pitch: pitch, position: position)
        return room
    }

    /// Moves the camera of the halls to a pose, built the same way as `halls(yaw:pitch:position:)`.
    static func place(_ room: Room, yaw: Float, pitch: Float, position: Vector3) {
        let left = Quat(axis: [0, 1, 0], angle: yaw)
        let right = Quat(axis: [1, 0, 0], angle: pitch)
        let rotation = Quat(
            x: left.w * right.x + left.x * right.w + left.y * right.z - left.z * right.y,
            y: left.w * right.y - left.x * right.z + left.y * right.w + left.z * right.x,
            z: left.w * right.z + left.x * right.y - left.y * right.x + left.z * right.w,
            w: left.w * right.w - left.x * right.x - left.y * right.y - left.z * right.z
        )
        room.scene.camera.components[Transform.self] = Transform(rotation: rotation, position: position)
    }

    @Test("A column against the sky keeps its own indirect light at the silhouette")
    func columnAgainstSkyDoesNotTakeBackgroundLight() async throws {
        let room = try await DynamicGlobalIllumination.room()
        room.farWall.components[Transform.self] = Transform(position: [0, 80, 0])
        room.scene.app.main.spawn("Silhouette column") {
            Mesh3DComponent(mesh: Mesh.generateCube(size: [0.21, 1.8, 0.21], renderDevice: room.scene.device), materials: [room.material])
            Transform(position: [0, 0, 0.4])
        }
        try room.scene.setSunIntensity(0)
        try room.scene.configure { $0.ambientOcclusion.isEnabled = false }
        try room.setMethod(.dynamic)
        _ = try await room.settle()

        let albedo = try await room.scene.render(.albedo)
        let image = try await room.scene.render(.indirectLighting, frames: 60)
        try #require(room.snapshot?.active == .dynamic)
        try DynamicGlobalIllumination.save(image, "gi014-column-silhouette")
        let y = image.height / 2
        let column = ((image.width / 2 - 100)..<(image.width / 2 + 100)).filter { albedo.getPixel(x: $0, y: y).green > 0.9 }
        let left = try #require(column.first)
        let right = try #require(column.last)
        try #require(column.count > 10 && column.count < 90 && column.count == right - left + 1)
        let centre = DynamicGlobalIllumination.light(image, (x: (left + right) / 2, y: y))
        #expect(centre < 0.025, "The room shades the face of the column")
        for x in [left, left + 1, right - 1, right] {
            let edge = DynamicGlobalIllumination.light(image, (x: x, y: y))
            #expect(edge <= centre + 0.025, "Silhouette pixel \(x) takes light from the sky: edge \(edge), centre \(centre)")
        }
    }

    @Test("Thin slats keep stable light where screen probe coverage is intermittent")
    func thinSlatsKeepStableLight() async throws {
        let room = try await Self.halls(yaw: 0, pitch: 0, position: [-4, 1.6, 4])
        for index in 0..<13 {
            let width = 0.006 + Float(index) * 0.002
            let x = -4.0 + Float(index - 6) * 0.14
            room.scene.app.main.spawn("Slat") {
                Mesh3DComponent(
                    mesh: Mesh.generateCube(size: [width, 1.4, 0.16], renderDevice: room.scene.device),
                    materials: [room.material]
                )
                Transform(position: [x, 1.6, 5.4])
            }
        }
        // Build the 15 hall meshes and 13 slats together so field completion
        // cannot change the probe sequence during this fixed-camera test.
        try room.synchronizeMeshFields(extraMeshes: 15 + 13)
        try room.scene.setSunIntensity(0)
        let target = RenderTexture(size: SizeInt(width: 1280, height: 720), scaleFactor: 1, format: .bgra8)
        var camera = try #require(room.scene.camera.components[Camera.self])
        camera.renderTarget = Camera(renderTarget: target).renderTarget
        room.scene.camera.components[Camera.self] = camera
        try room.scene.configure {
            $0.globalIllumination = .dynamic
            $0.ambientOcclusion.isEnabled = false
        }
        for _ in 0..<100 {
            try await room.scene.app.update()
        }
        try #require(room.snapshot?.active == .dynamic)

        // Intermittent coverage can look stable over a short sequence. Track each
        // pixel's extrema across later placements without retaining all the images.
        let columns = 80..<1200, rows = 60..<660
        var darkest = [Float](repeating: 1, count: columns.count * rows.count)
        var brightest = [Float](repeating: 0, count: darkest.count)
        var largest: Float = 0
        for frameIndex in 0..<100 {
            try await room.scene.app.update()
            let frame = try #require(try await room.scene.device.readImage(from: target))
            if frameIndex == 0 {
                let strip = (600..<680).map { frame.getPixel(x: $0, y: 360).green }
                try #require((strip.max() ?? 0) - (strip.min() ?? 0) > 0.1, "The central slat must be visible")
            }
            var index = 0
            for y in rows {
                for x in columns {
                    let light = frame.getPixel(x: x, y: y).green
                    darkest[index] = min(darkest[index], light)
                    brightest[index] = max(brightest[index], light)
                    largest = max(largest, 255 * (brightest[index] - darkest[index]))
                    index += 1
                }
            }
        }
        #expect(largest <= 20, "Thin slat flicker reached \(largest) levels at a fixed camera")
    }

    @Test("The door and roof edges have stable screen-probe lighting at a still camera")
    func openingEdgesKeepStableLight() async throws {
        let room = try await Self.halls(yaw: 3.525002, pitch: -0.4649998, position: [-2.424317, 1.5439193, 5.8900294])
        let emitter = PBRMaterial()
        emitter.baseColorFactor = [0.6, 0.8, 1, 1]
        emitter.emissiveFactor = [0.5, 0.75, 1]
        emitter.emissiveStrength = 3
        room.scene.app.main.spawn("Light-only bar") {
            Mesh3DComponent(
                mesh: Mesh.generateCube(size: [1.5, 0.15, 5], renderDevice: room.scene.device),
                materials: [emitter],
                castShadows: false,
                receiveShadows: true
            )
            Transform(position: [-3.75, 3.4, 5])
            GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
        }
        try room.scene.setSunIntensity(3)
        room.scene.sun.components[Transform.self] = Transform(rotation: Quat.euler([0.3, 1.3, 0]))
        let target = RenderTexture(size: SizeInt(width: 1280, height: 720), scaleFactor: 1, format: .bgra8)
        var camera = try #require(room.scene.camera.components[Camera.self])
        camera.renderTarget = Camera(renderTarget: target).renderTarget
        room.scene.camera.components[Camera.self] = camera
        try room.scene.configure {
            $0.globalIllumination = .dynamic
            $0.ambientOcclusion.isEnabled = false
        }
        for _ in 0..<60 {
            try await room.scene.app.update()
        }
        try #require(room.snapshot?.active == .dynamic)

        var frames: [Image] = []
        for _ in 0..<12 {
            try await room.scene.app.update()
            frames.append(try #require(try await room.scene.device.readImage(from: target)))
        }
        let regions = [
            ("entrance lintel", 584..<593, 519..<526),
            ("roof opening", 617..<655, 365..<400)
        ]
        for (name, columns, rows) in regions {
            var change: Float = 0
            for y in rows {
                for x in columns {
                    let samples = frames.map { $0.getPixel(x: x, y: y).green }
                    let lowest = try #require(samples.min())
                    let highest = try #require(samples.max())
                    change = max(change, (highest - lowest) * 255)
                }
            }
            #expect(change <= 15, "Opening-edge flicker at the \(name): \(change) displayed levels")
        }
    }

    /// CORTAO keeps its history while the camera turns: the creases of the hall do not break into grain.
    @Test("CORTAO occlusion stays close to its converged value while the camera turns")
    func cortaoHoldsHistoryWhileTurning() async throws {
        let position: Vector3 = [-4, 1.6, 4]
        let pitch: Float = -0.35
        let room = try await Self.halls(yaw: 0.6, pitch: pitch, position: position)
        try room.scene.configure {
            $0.ambientOcclusion = ScreenSpaceAO3D(isEnabled: true, technique: .cortao)
            $0.ambientOcclusion.temporalAccumulation = true
        }
        _ = try await room.scene.render(.ambientOcclusion, frames: 60)
        // A steady turn of about one degree per frame, as a player looks around.
        var yaw: Float = 0.6
        for _ in 0..<16 {
            yaw += 0.02
            Self.place(room, yaw: yaw, pitch: pitch, position: position)
            _ = try await room.scene.render(.ambientOcclusion, frames: 1)
        }
        // Read once more at the final pose to let the camera transform reach the render world.
        let turning = try await room.scene.render(.ambientOcclusion, frames: 1)
        let still = try await room.scene.render(.ambientOcclusion, frames: 60)
        try room.scene.configure { $0.ambientOcclusion.technique = .ssao }
        let ssao = try await room.scene.render(.ambientOcclusion, frames: 4)
        try #require(still.data != ssao.data, "The CORTAO pass must run in this fixture")
        try DynamicGlobalIllumination.save(turning, "cortao-halls-turning")
        try DynamicGlobalIllumination.save(still, "cortao-halls-still")
        let moving = Array(turning.data)
        let converged = Array(still.data)
        var total = 0
        var far = 0
        var count = 0
        for index in stride(from: 0, to: converged.count, by: 4) where converged[index] < 250 || moving[index] < 250 {
            let difference = abs(Int(moving[index]) - Int(converged[index]))
            total += difference
            far += difference > 12 ? 1 : 0
            count += 1
        }
        try #require(count > 0, "The halls must contain visible contact occlusion")
        let mean = Float(total) / Float(count)
        let share = Float(far) / Float(count)
        #expect(share <= 0.15, "While turning: mean difference \(mean) steps, \(share) of the occluded pixels off by more than 12 steps")
    }
}
#endif
