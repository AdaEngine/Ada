import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Testing

@testable import StormPassScene

@Suite struct FinishTests {
    @Test func wheelSurfaces() throws {
        let vehicle = Geometry.vehicle()
        for wheel in 0..<6 {
            let z = Float(wheel % 3 - 1) * 1.42
            let points = vehicle.vertices.filter { $0.position.w == 3 && $0.material.w == Float(wheel) }
            let surfaces = Set(points.map { Int($0.normal.w) })
            #expect(surfaces.count >= 4)
            let radial = points.map { Foundation.hypot($0.position.y - 0.54, $0.position.z - z) }
            let radius = try #require(radial.max())
            #expect(abs(radius - 0.54) < 0.0001)
            let shoulder = points.filter { vertex in
                let p = vertex.position
                let r = Foundation.hypot(p.y - 0.54, p.z - z)
                return abs(p.x) > 1.15 && r > 0.32 && r < 0.50
            }
            let profile = Set(shoulder.map { Int((abs($0.position.x) * 1000).rounded()) })
            #expect(profile.count >= 6)
            #expect(shoulder.allSatisfy { $0.position.x * $0.normal.x > 0 })
        }
    }

    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STORM_FINISH"] != nil))
    func steelAndRubber() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["STORM_FINISH"])
        unsafe RenderEngine.configurations.preferredBackend = .saga
        unsafe RenderEngine.configurations.upscaling = .disabled
        let target = try await NativeTarget(Options(["--fly", "960x540"]))
        for side: Float in [-1, 1] {
            var pose = FilmFrame(time: 26)
            let heights = side < 0 ? pose.left : pose.rightWheels
            var patterns = [[Int]]()
            pose.right = [0, 0, side, 0]
            pose.up = [0, 1, 0, 1]
            pose.forward = [-side, 0, 0, 0.47]
            for axle in 0...3 {
                let body = axle == 3
                let height = body ? pose.rover.y : heights[axle]
                let z = body ? pose.rover.z : pose.rover.z + Float(axle - 1) * 1.42
                pose.eye = [2.67 * side, body ? pose.rover.y + 1.45 : height + 0.54, z, 26]
                target.film.status.publish(pose)
                target.film.move(26)
                for _ in 0..<12 { try await target.app.update() }
                try await target.app.waitForPipelinedUpdates()
                try target.film.status.validate()
                let result = try await target.device.readImage(from: target.texture)
                let bytes = try #require(result).data
                try #require(bytes.count == 960 * 540 * 4)
                let suffix = ["-rear", "-wheel", "-front", "-body"][axle]
                let name = (side < 0 ? "left" : "right") + suffix
                try bytes.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".bgra"))
                if body { continue }
                // Front-on, the machined lip projects to ~96 px and the sidewall to ~150.
                func light(_ radius: Range<Int>) -> Int {
                    var total = 0
                    var count = 0
                    for y in -175...175 {
                        for x in -175...175 {
                            let squared = x * x + y * y
                            if squared < radius.lowerBound * radius.lowerBound || squared >= radius.upperBound * radius.upperBound { continue }
                            total += Int(bytes[4 * ((270 + y) * 960 + 480 + x) + 1])
                            count += 1
                        }
                    }
                    return total / max(1, count)
                }
                // Same lighting and angle on one side. Compare warm stains on the rim.
                var pattern = [Int]()
                for y in -110..<110 {
                    for x in -110..<110 {
                        let r = x * x + y * y
                        guard r >= 94 * 94 && r <= 107 * 107 else { continue }
                        let i = 4 * ((270 + y) * 960 + 480 + x)
                        pattern.append(Int(bytes[i + 2]) - Int(bytes[i + 1]))
                    }
                }
                for previous in patterns {
                    let changed = zip(pattern, previous).filter { abs($0 - $1) > 3 }.count
                    #expect(changed > pattern.count / 20)
                }
                patterns.append(pattern)
                let rim = light(94..<107)
                let rubber = light(141..<164)
                #expect(rim > rubber + 22)
                #expect(rubber > 9)
            }
        }
    }
}
