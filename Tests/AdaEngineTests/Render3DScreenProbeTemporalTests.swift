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

/// Specification 014, User Stories 1 and 2: the noise and the response of the screen probes.
extension Render3DGPUTests.ScreenProbes {
    typealias DynamicGlobalIllumination = Render3DGPUTests.DynamicGlobalIllumination

    /// Pixels of the far wall of the room fixtures, away from its edges.
    static let farWall = (columns: stride(from: 180, through: 460, by: 4), rows: stride(from: 100, through: 300, by: 4))
    /// Floor and lower walls of the room fixtures.
    static let lowerRoom = (columns: stride(from: 120, to: 520, by: 4), rows: stride(from: 330, to: 470, by: 4))
    /// The whole frame, every eighth pixel.
    static let wholeFrame = (columns: stride(from: 4, to: 640, by: 8), rows: stride(from: 4, to: 480, by: 8))

    static func pixels(_ columns: some Sequence<Int>, _ rows: some Sequence<Int>) -> [(x: Int, y: Int)] {
        rows.flatMap { row in columns.map { (x: $0, y: row) } }
    }

    /// The value a debug view shows at a pixel: the sky visibility view writes it unencoded, the indirect light view
    /// as `light / (1 + light)` in sRGB.
    static func shown(_ image: Image, _ pixel: (x: Int, y: Int), view: GlobalIlluminationDebugView3D) -> Float {
        view == .skyVisibility ? image.getPixel(x: pixel.x, y: pixel.y).green : decodedIndirect(image, pixel.x, pixel.y)
    }

    /// The change in decoded indirect light that one step of the 8-bit image makes at a pixel.
    static func indirectQuantum(_ image: Image, _ pixel: (x: Int, y: Int)) -> Float {
        func decode(_ value: Float) -> Float {
            let linear = value <= 0.04045 ? value / 12.92 : Foundation.pow((value + 0.055) / 1.055, 2.4)
            return linear / max(1 - linear, 1.0e-3)
        }
        let stored = image.getPixel(x: pixel.x, y: pixel.y).green
        return decode(min(stored + 1 / 255, 1)) - decode(stored)
    }

    /// The share of the settled change from `before` to `after` that `during` has made, over the pixels whose settled
    /// change exceeds `threshold`.
    static func progress(
        before: Image,
        during: Image,
        after: Image,
        pixels: [(x: Int, y: Int)],
        view: GlobalIlluminationDebugView3D,
        threshold: Float = 0.02
    ) -> (share: Float, pixels: Int) {
        var made: Float = 0
        var settled: Float = 0
        var count = 0
        for pixel in pixels {
            let start = shown(before, pixel, view: view)
            let change = shown(after, pixel, view: view) - start
            guard Swift.abs(change) > threshold else {
                continue
            }
            made += (shown(during, pixel, view: view) - start) * (change > 0 ? 1 : -1)
            settled += Swift.abs(change)
            count += 1
        }
        return (settled > 0 ? made / settled : 0, count)
    }

    /// The mean change between consecutive frames relative to the mean light, over the pixels.
    static func flicker(_ frames: [Image], pixels: [(x: Int, y: Int)]) -> Float {
        var change: Float = 0
        var level: Float = 0
        for (first, second) in zip(frames, frames.dropFirst()) {
            for pixel in pixels {
                let a = decodedIndirect(first, pixel.x, pixel.y)
                let b = decodedIndirect(second, pixel.x, pixel.y)
                change += Swift.abs(a - b)
                level += (a + b) / 2
            }
        }
        return level > 0 ? change / level : 0
    }

    static func consecutiveFrames(_ room: Room, count: Int) async throws -> [Image] {
        var frames: [Image] = []
        for _ in 0..<count {
            frames.append(try await room.render(frames: 1))
        }
        return frames
    }

    static func setSun(_ room: Room, intensity: Float) throws {
        var light = try #require(room.scene.sun.components[DirectionalLightComponent.self])
        light.intensity = intensity
        light.castShadows = false
        room.scene.sun.components[DirectionalLightComponent.self] = light
        room.scene.sun.components[Transform.self] = Transform(rotation: Quat.euler([0.3, 1.55, 0]))
    }

    // MARK: Guided rays (FR-304, Phase 4)

    @Test("FR-304: rays guided by the probes' history flicker less on a sun patch's bounce than unguided rays")
    func guidedRaysFlickerLess() async throws {
        func flicker(guided: Bool) async throws -> Float {
            let room = try await Self.bounceRoom()
            try room.synchronizeMeshFields()
            let renderWorld = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
            // The probes' own light: the pixels' temporal filter would hide the change the rays make (human decision,
            // 2026-12-09).
            renderWorld.insertResource(ScreenProbeTuning3D(guidesRays: guided, filtersPixels: false))
            try room.setMethod(.dynamic)
            _ = try await room.settle()
            try room.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
            _ = try await room.render(frames: 16)
            let frames = try await Self.consecutiveFrames(room, count: 48)
            try DynamicGlobalIllumination.save(frames[0], guided ? "gi014-guided-rays" : "gi014-unguided-rays")
            return Self.flicker(frames, pixels: Self.pixels(Self.wholeFrame.columns, Self.wholeFrame.rows))
        }
        let guided = try await flicker(guided: true)
        let unguided = try await flicker(guided: false)
        #expect(guided > 0 && unguided > 0, "guided \(guided) unguided \(unguided)")
        // Two unguided runs differ by about 0.3%. On an RTX 4070 the guided rays measured 6% less change before the
        // filtered cache lookups, 2.6 to 3% after them; 1.5% is five times the run-to-run spread (human decision, 2026-12-09).
        #expect(guided < unguided * 0.985, "Frame-to-frame change of the indirect light: guided \(guided), unguided \(unguided)")
    }

    // MARK: Stable light (SC-305, User Story 1)

    @Test("SC-305: with a still camera the indirect light of the far wall changes by at most 2% between frames")
    func stillCameraKeepsItsLight() async throws {
        let room = try await Self.bounceRoom()
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        try room.scene.configure { $0.globalIlluminationDebugView = .indirectLight }
        _ = try await room.render(frames: 60)
        let frames = try await Self.consecutiveFrames(room, count: 4)
        try DynamicGlobalIllumination.save(frames[0], "gi014-still-indirect")
        var worst: (excess: Float, x: Int, y: Int, first: Float, second: Float) = (0, 0, 0, 0, 0)
        var mean: Float = 0
        let wall = Self.pixels(Self.farWall.columns, Self.farWall.rows)
        for (first, second) in zip(frames, frames.dropFirst()) {
            for pixel in wall {
                let a = Self.decodedIndirect(first, pixel.x, pixel.y)
                let b = Self.decodedIndirect(second, pixel.x, pixel.y)
                mean += a / Float(wall.count * (frames.count - 1))
                // One step of the 8-bit image is the finest change it can show; with temporal upscaling the probes move
                // with the jittered image, and SC-305 allows one step more.
                let steps: Float = DynamicGlobalIllumination.temporalRenderScale == nil ? 1 : 2
                let allowed = 0.02 * Swift.max(a, b) + steps * Swift.max(Self.indirectQuantum(first, pixel), Self.indirectQuantum(second, pixel))
                let excess = Swift.abs(a - b) - allowed
                if excess > worst.excess {
                    worst = (excess, pixel.x, pixel.y, a, b)
                }
            }
        }
        #expect(mean > 0.02, "The far wall receives too little bounce to measure: \(mean)")
        #expect(worst.excess <= 0, "Largest change beyond 2%: \(worst)")
    }

    @Test("SC-305: the sky visibility of pixels four apart along a row differs by at most 0.02")
    func skyVisibilityIsSmoothAlongARow() async throws {
        let room = try await DynamicGlobalIllumination.skylightRoom()
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
        let view = try await room.render(frames: 60)
        try DynamicGlobalIllumination.save(view, "gi014-skylight-rows")
        // The floor row of Milestone 1's check, and a row of the far wall.
        for (row, columns) in [(411, 200...440), (240, 200...440)] {
            let values = columns.map { DynamicGlobalIllumination.average(view, x: $0, y: row, radius: 0) }
            #expect(DynamicGlobalIllumination.largestStep(values) <= 0.02, "Row \(row): largest step \(DynamicGlobalIllumination.largestStep(values))")
        }
    }

    // MARK: Prompt response (SC-306, User Story 2)

    @Test("SC-306: removing and returning the roof moves the sky light 90% of the way within six frames, and the indirect light as far as the surface cache")
    func roofChangesSettleWithinSixFrames() async throws {
        let room = try await DynamicGlobalIllumination.room()
        let roof = try #require(room.ceiling.components[Transform.self])
        // The sun lets a patch in through the opened roof, whose bounce is the indirect light that changes.
        try Self.setSun(room, intensity: 3)
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        let pixels = Self.pixels(Self.wholeFrame.columns, Self.wholeFrame.rows)
        var shares: [GlobalIlluminationDebugView3D: (opens: Float, closes: Float)] = [:]
        for view in [GlobalIlluminationDebugView3D.skyVisibility, .surfaceLight, .indirectLight] {
            try room.scene.configure { $0.globalIlluminationDebugView = view }
            let closed = try await room.render(frames: 60)
            room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
            let opening = try await room.render(frames: 6)
            let opened = try await room.render(frames: 60)
            room.ceiling.components[Transform.self] = roof
            let closing = try await room.render(frames: 6)
            let reclosed = try await room.render(frames: 60)
            try DynamicGlobalIllumination.save(opening, "gi014-roof-opening-\(view.rawValue)")
            try DynamicGlobalIllumination.save(closing, "gi014-roof-closing-\(view.rawValue)")
            let opens = Self.progress(before: closed, during: opening, after: opened, pixels: pixels, view: view)
            let closes = Self.progress(before: opened, during: closing, after: reclosed, pixels: pixels, view: view)
            #expect(opens.pixels > 50 && closes.pixels > 50, "\(view): too few pixels change: \(opens) \(closes)")
            shares[view] = (opens.share, closes.share)
        }
        let sky = try #require(shares[.skyVisibility])
        #expect(sky.opens >= 0.9, "Removing the roof, six frames make \(sky.opens) of the change of the sky light")
        #expect(sky.closes >= 0.9, "Returning the roof, six frames make \(sky.closes) of the change of the sky light")
        // The bounced light comes from the surface cache, which Milestone 2 refreshes over many frames: the probes must
        // add no delay of their own, so their light goes at least as far as the cache's within the same frames.
        let cache = try #require(shares[.surfaceLight])
        let indirect = try #require(shares[.indirectLight])
        #expect(indirect.opens >= cache.opens, "Removing the roof: indirect light \(indirect.opens), surface cache \(cache.opens)")
        #expect(indirect.closes >= cache.closes, "Returning the roof: indirect light \(indirect.closes), surface cache \(cache.closes)")
    }

    @Test("SC-306: the floor a moving box leaves regains its sky light within six frames")
    func movingBoxLeavesNoShadow() async throws {
        let room = try await DynamicGlobalIllumination.room()
        room.ceiling.components[Transform.self] = Transform(position: [0, 40, 0])
        let box = room.scene.app.main.spawn("Box") {
            Mesh3DComponent(mesh: Mesh.generateCube(size: [0.8, 0.8, 0.8], renderDevice: room.scene.device), materials: [room.material])
            Transform(position: [-0.9, -1.1, 0.6])
        }
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
        let before = try await room.render(frames: 60)
        box.components[Transform.self] = Transform(position: [0.9, -1.1, 0.6])
        let during = try await room.render(frames: 6)
        let after = try await room.render(frames: 60)
        try DynamicGlobalIllumination.save(during, "gi014-moving-box")
        let moved = Self.progress(
            before: before,
            during: during,
            after: after,
            pixels: Self.pixels(Self.lowerRoom.columns, Self.lowerRoom.rows),
            view: .skyVisibility
        )
        #expect(moved.pixels > 50, "Too few pixels change: \(moved)")
        #expect(moved.share >= 0.9, "Six frames after the box moved: \(moved.share) of the change")
    }

    @Test("SC-306: surfaces that a fast turn brings into view settle within six frames")
    func fastTurnSettlesWithinSixFrames() async throws {
        let room = try await DynamicGlobalIllumination.skylightRoom()
        // The sun through the opening lights a strip of the floor, whose bounce the indirect view shows.
        try Self.setSun(room, intensity: 3)
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        let pixels = Self.pixels(Self.wholeFrame.columns, Self.wholeFrame.rows)
        for view in [GlobalIlluminationDebugView3D.skyVisibility, .indirectLight] {
            try room.scene.configure { $0.globalIlluminationDebugView = view }
            room.scene.camera.components[Transform.self] = Transform(position: [0, 0, -1.5])
            _ = try await room.render(frames: 60)
            // A quarter turn in one frame, toward the left wall: a rotation, not a cut, so the history stays.
            room.scene.camera.components[Transform.self] = Transform(rotation: Quat(axis: .up, angle: .pi / 2), position: [0, 0, -1.5])
            let turned = try await room.render(frames: 6)
            let settled = try await room.render(frames: 60)
            try DynamicGlobalIllumination.save(turned, "gi014-fast-turn-\(view.rawValue)")
            var error: Float = 0
            var level: Float = 0
            for pixel in pixels {
                let target = Self.shown(settled, pixel, view: view)
                error += Swift.abs(Self.shown(turned, pixel, view: view) - target)
                level += target
            }
            #expect(level > 0, "\(view): nothing to measure")
            #expect(error <= level * 0.1, "\(view): six frames after the turn the light is \(error / level) off its settled value")
        }
    }

    @Test("SC-306: the sun's field visibility follows the roof within four frames")
    func sunVisibilityFollowsTheRoofWithinFourFrames() async throws {
        let room = try await DynamicGlobalIllumination.room()
        let roof = try #require(room.ceiling.components[Transform.self])
        // Only the sun: light that the white walls trade among themselves stays in a closed room.
        for entity in room.shell {
            entity.components[GlobalIlluminationOccluder3D.self] = GlobalIlluminationOccluder3D(isOccluder: true, contributesLight: false)
        }
        try room.setMethod(.dynamic)
        try Self.setSun(room, intensity: 3)
        _ = try await room.settle()
        func floorLight(_ image: Image) -> Float {
            let pixels = Self.pixels(Self.lowerRoom.columns, Self.lowerRoom.rows)
            return pixels.reduce(0) { $0 + DynamicGlobalIllumination.light(image, $1) } / Float(pixels.count)
        }
        let closed = floorLight(try await room.render(frames: 30))
        room.ceiling.components[Transform.self] = Transform(position: [200, 0, 0])
        let opening = floorLight(try await room.render(frames: 4))
        let opened = floorLight(try await room.render(frames: 30))
        room.ceiling.components[Transform.self] = roof
        let covering = floorLight(try await room.render(frames: 4))
        #expect(opened >= closed * 3, "closed \(closed) opened \(opened)")
        #expect(opening - closed >= (opened - closed) * 0.9, "closed \(closed) opened \(opened) after four frames \(opening)")
        #expect(covering - closed <= (opened - closed) * 0.1, "closed \(closed) opened \(opened) after four frames \(covering)")
    }

    @Test("Edge case R13: a camera cut drops the history of every probe")
    func cameraCutDropsTheHistory() async throws {
        // A wide flat ground, and a jump of 20 metres straight back, beyond the finest range of the field: the ground
        // that the new view sees ahead of the old camera reprojects onto the old view's ground, in the same plane and
        // facing the same way, so only the cut keeps its probes from taking that history.
        let room = try await DynamicGlobalIllumination.room()
        for entity in room.shell {
            entity.components[Transform.self] = Transform(position: [0, 80, 0])
        }
        room.scene.app.main.spawn("Ground") {
            Mesh3DComponent(mesh: Mesh.generateCube(size: [200, 0.2, 200], renderDevice: room.scene.device), materials: [room.material])
            Transform(position: [0, -1.6, 0])
        }
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        room.scene.camera.components[Transform.self] = Transform(position: [0, 0, -21.5])
        let renderWorld = try #require(room.scene.app.getSubworldBuilder(by: .renderWorld))
        let views = try #require(renderWorld.getResource(SkyVisibility3DViews.self))
        // The first frames after the move: one of them is the cut, in which no probe keeps a history.
        var frames: [ScreenProbeCounters] = []
        for _ in 0..<3 {
            _ = try await room.render(frames: 1)
            let downloaded = try await views.screenProbeCounters(view: room.scene.camera.id)
            frames.append(try #require(downloaded, "The view has no probes"))
        }
        #expect(frames.allSatisfy { $0.validProbes > 0 }, "\(frames)")
        #expect(frames.contains { $0.rejectedHistory >= $0.validProbes }, "No frame after the cut dropped every history: \(frames)")
        // A still camera keeps the history of most probes.
        _ = try await room.render(frames: 4)
        let downloaded = try await views.screenProbeCounters(view: room.scene.camera.id)
        let settled = try #require(downloaded)
        #expect(settled.rejectedHistory < settled.validProbes / 2, "A still camera rejects too much history: \(settled)")
    }
}
#endif
