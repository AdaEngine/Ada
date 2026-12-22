import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Testing

@testable import StormPassScene

@Suite struct BeaconTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func beaconOnlyInFront() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        unsafe RenderEngine.configurations.upscaling = .disabled
        let target = try await NativeTarget(Options(["--fly", "640x360"]))
        var pose = FilmFrame(time: 24)
        let eye = SIMD3<Float>(-1.48, pose.rover.y + 1.43, pose.rover.z + 1.42)
        let lamp = SIMD3<Float>(-0.44, pose.rover.y + 2.01, pose.rover.z - 0.92)
        pose.eye = Quad(eye, 24)
        func center(_ direction: SIMD3<Float>, name: String) async throws -> (red: Int, blue: Int) {
            let forward = unit(direction)
            let right = unit(crossProduct([0, 1, 0], forward))
            pose.right = Quad(right, 0)
            pose.up = Quad(crossProduct(forward, right), 1)
            pose.forward = Quad(forward, 0.52)
            target.film.status.publish(pose)
            target.film.move(24)
            for _ in 0..<12 { try await target.app.update() }
            try await target.app.waitForPipelinedUpdates()
            try target.film.status.validate()
            let result = try await target.device.readImage(from: target.texture)
            let image = try #require(result)
            let offset = (image.width * (image.height / 2) + image.width / 2) * 4
            if let folder = ProcessInfo.processInfo.environment["STORM_CAPTURE"] {
                try image.data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".bgra"))
            }
            return (Int(image.data[offset + 2]), Int(image.data[offset]))
        }
        let away = try await center(eye - lamp, name: "away")
        #expect(away.red - away.blue < 45)
        let visible = try await center(lamp - eye, name: "visible")
        #expect(visible.red > 160)
    }
}
