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

/// Specification 014, SC-305: the screen probes leave no blotches of the size of their tiles on open ground.
extension Render3DGPUTests.ScreenProbes {
    /// A yard with a crate and a pillar in front of a building with an entrance, the outside of the walk-through demo.
    static func yard() async throws -> Room {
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
        box("Crate", [-9, 0, -6], [-7.5, 1.5, -4.5])
        box("Pillar", [-10, 0, -2], [-9.4, 5, -1.4])
        box("Front wall, west", [-8, 0, 0], [-5, 4, 0.3])
        box("Front wall, east", [-3.5, 0, 0], [8, 4, 0.3])
        box("Lintel", [-5, 2.5, 0], [-3.5, 4, 0.3])
        box("Back wall", [-8, 0, 9.7], [8, 4, 10])
        box("Side wall", [-8, 0, 0.3], [-7.7, 4, 9.7])
        box("Roof", [-8, 4, 0], [8, 4.3, 10])
        room.scene.camera.components[Transform.self] = Transform(rotation: Quat(axis: [1, 0, 0], angle: 0.3), position: [-8.2, 1.8, -10])
        return room
    }

    /// The share of the pixels in a region that differ by more than one 8-bit step from the region smoothed over about
    /// a tile: blotches of the size of a tile, not the steps of the 8-bit gradient.
    static func blotchShare(_ image: Image, columns: Range<Int>, rows: Range<Int>) -> Float {
        let radius = 8
        let pad = 2 * radius
        let width = columns.count + 2 * pad
        let height = rows.count + 2 * pad
        var values = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let column = min(max(columns.lowerBound - pad + x, 0), image.width - 1)
                let row = min(max(rows.lowerBound - pad + y, 0), image.height - 1)
                values[y * width + x] = image.getPixel(x: column, y: row).green * 255
            }
        }
        // Two passes of a box filter along each axis.
        func blur(_ input: [Float], horizontal: Bool) -> [Float] {
            var output = input
            let length = horizontal ? width : height
            for line in 0..<(horizontal ? height : width) {
                func index(_ position: Int) -> Int {
                    horizontal ? line * width + position : position * width + line
                }
                for position in 0..<length {
                    let low = max(position - radius, 0)
                    let high = min(position + radius, length - 1)
                    var sum: Float = 0
                    for other in low...high {
                        sum += input[index(other)]
                    }
                    output[index(position)] = sum / Float(high - low + 1)
                }
            }
            return output
        }
        var smooth = values
        for _ in 0..<2 {
            smooth = blur(blur(smooth, horizontal: true), horizontal: false)
        }
        var blotched = 0
        for y in pad..<(height - pad) {
            for x in pad..<(width - pad) where Swift.abs(values[y * width + x] - smooth[y * width + x]) > 1 {
                blotched += 1
            }
        }
        return Float(blotched) / Float(columns.count * rows.count)
    }

    @Test("SC-305: the sky visibility of open ground shows no blotches of the size of the probes' tiles")
    func openGroundHasNoTileBlotches() async throws {
        let room = try await Self.yard()
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
        let view = try await room.render(frames: 60)
        try DynamicGlobalIllumination.save(view, "gi014-yard-sky")
        // The ground in front of the crate, below its contact shadow.
        let share = Self.blotchShare(view, columns: 64..<576, rows: 340..<470)
        #expect(share <= 0.005, "Share of the ground off its smoothed light by more than a step: \(share)")
    }

    /// The share of the pixels whose sky visibility changes by more than `steps` 8-bit steps between consecutive frames.
    static func flickeringShare(_ frames: [Image], steps: Float, columns: Range<Int>? = nil, rows: Range<Int>? = nil) -> Float {
        var flickering = 0
        var count = 0
        for (first, second) in zip(frames, frames.dropFirst()) {
            let columns = columns ?? 1..<first.width
            let rows = rows ?? 1..<first.height
            for y in stride(from: rows.lowerBound, to: rows.upperBound, by: 2) {
                for x in stride(from: columns.lowerBound, to: columns.upperBound, by: 2) {
                    let change = Swift.abs(first.getPixel(x: x, y: y).green - second.getPixel(x: x, y: y).green) * 255
                    if change > steps {
                        flickering += 1
                    }
                    count += 1
                }
            }
        }
        return Float(flickering) / Float(max(count, 1))
    }

    @Test("SC-305: with a still camera the sky visibility of a pixel stays put between frames, in corners too")
    func skyVisibilityHoldsStillInCorners() async throws {
        let room = try await Self.yard()
        try room.setMethod(.dynamic)
        _ = try await room.settle()
        try room.scene.configure { $0.globalIlluminationDebugView = .skyVisibility }
        _ = try await room.render(frames: 60)
        let frames = try await Self.consecutiveFrames(room, count: 16)
        try DynamicGlobalIllumination.save(frames[15], "gi014-yard-still")
        let share = Self.flickeringShare(frames, steps: 2)
        #expect(share <= 0.004, "Share of the pixels whose sky changes by more than two steps between frames: \(share)")
    }

    @Test("The walls near the GIWalk skylight stay stable to one displayed level")
    func skylightCornerDoesNotFlicker() async throws {
        let room = try await DynamicGlobalIllumination.room()
        for wall in room.shell {
            wall.components[Transform.self] = Transform(position: [0, 80, 0])
        }
        func box(_ name: String, _ low: Vector3, _ high: Vector3) {
            room.scene.app.main.spawn(name) {
                Mesh3DComponent(mesh: Mesh.generateCube(size: high - low, renderDevice: room.scene.device), materials: [room.material])
                Transform(position: (low + high) * 0.5)
            }
        }
        box("Floor", [-8, -0.2, 0], [0, 0, 10])
        box("Front wall", [-8, 0, 0], [0, 4, 0.3])
        box("Left wall", [-8, 0, 0.3], [-7.7, 4, 9.7])
        box("Right wall", [-0.3, 0, 0.3], [0, 4, 9.7])
        box("Back wall", [-8, 0, 9.7], [0, 4, 10])
        box("Left roof", [-8, 4, 0], [-4.5, 4.3, 10])
        box("Right roof", [-3, 4, 0], [0, 4.3, 10])
        let yaw = Quat(axis: [0, 1, 0], angle: -0.585)
        let pitch = Quat(axis: [1, 0, 0], angle: -0.33)
        let rotation = Quat(x: yaw.w * pitch.x, y: yaw.y * pitch.w, z: -yaw.y * pitch.x, w: yaw.w * pitch.w)
        room.scene.camera.components[Transform.self] = Transform(rotation: rotation, position: [-4.25, 1.8, 4.6])
        try room.scene.configure {
            $0.globalIllumination = .dynamic
            $0.globalIlluminationDebugView = .skyVisibility
            $0.ambientOcclusion.isEnabled = false
        }
        let settled = try await room.settle()
        try #require(room.snapshot?.active == .dynamic)
        let columns = (settled.width * 18 / 100)..<(settled.width * 46 / 100)
        let rows = (settled.height * 54 / 100)..<(settled.height * 74 / 100)
        let visibility = rows.flatMap { y in columns.map { x in settled.getPixel(x: x, y: y).green } }
        let darkest = try #require(visibility.min())
        let brightest = try #require(visibility.max())
        try #require(brightest - darkest >= 3.0 / 255.0 && brightest < 0.25, "The crop must cover a dark wall with visible sky variation")

        let frames = try await Self.consecutiveFrames(room, count: 32)
        try DynamicGlobalIllumination.save(settled, "gi-skylight-corner")
        let share = Self.flickeringShare(frames, steps: 0.5, columns: columns, rows: rows)
        print("One-level sky visibility flicker near the skylight corner: \(share)")
        #expect(share <= 0.015, "One-level sky visibility flicker near the skylight corner: \(share)")
    }
}
#endif
