import AdaEngine
import Foundation
import Testing

@testable import StormPassScene

extension StormPassTests {
    @Test(arguments: ["Valley", "River", "Sedges", "Basalt", "Rover", "Contact"])
    func studioCanImportEveryModel(name: String) throws {
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: project.appendingPathComponent("Assets/Models/\(name).glb"))
        #expect(throws: Never.self) {
            _ = try NativeGLTFLoader().load(data: bytes, allowExternalResources: false)
        }
    }

    @Test func flightClockAndReset() {
        var flight = Flight()
        var controls = FlightControls()
        controls.pause = true
        controls.preset = 36
        let ford = flight.update(controls, seconds: 0.02)
        #expect(ford.eye == FilmFrame(time: 36).eye)
        controls.direction = [0, 1, 0]
        controls.look = [250, -1200]
        let moved = flight.update(controls, seconds: 0.05)
        #expect(moved.eye.y > ford.eye.y)
        #expect(moved.eye.w == 36)
        #expect(moved.forward != ford.forward)
        #expect(abs(flight.pitch) < Float.pi / 2)
        controls.focused = false
        let frozen = flight.update(controls, seconds: 1)
        #expect(frozen.eye == moved.eye)
        #expect(frozen.forward == moved.forward)
        controls = FlightControls()
        controls.reset = true
        #expect(flight.update(controls, seconds: 0.05).eye == ford.eye)
        controls.preset = 57
        #expect(flight.update(controls, seconds: 0.05).contact.z == 1)
    }

    @Test func flightClearsRenderedRidge() {
        var flight = Flight()
        var controls = FlightControls()
        let delta = SIMD2<Float>(-651.8983 - flight.eye.x, -860 - flight.eye.z)
        let view = flight.frame.forward
        controls.fast = true
        let yaw: Float = Foundation.atan2(delta.x, delta.y) - Foundation.atan2(view.x, view.z)
        controls.look = SIMD2<Float>(yaw / 0.003, flight.pitch / 0.003)
        controls.direction = [0, 0, 1]
        let step: Float = Foundation.sqrt((delta * delta).sum()) / 360
        _ = flight.update(controls, seconds: step)
        controls.look = .zero
        _ = flight.update(controls, seconds: step)
        controls.direction = [0, -1, 0]
        for _ in 0..<12 { _ = flight.update(controls, seconds: 0.1) }
        // Halfway along a triangle edge where the continuous surface dips below the mesh.
        let edge = (Valley.height(-653, -860) + Valley.height(-650.7966, -860)) * 0.5
        #expect(abs(flight.eye.x + 651.8983) < 0.001)
        #expect(abs(flight.eye.z + 860) < 0.001)
        #expect(flight.eye.y >= edge + 1.24)
    }

    @Test func flightSpeedAndTerrain() {
        var normal = Flight()
        var fast = normal
        var split = normal
        var controls = FlightControls()
        controls.direction = [0, 1, 0]
        let initial = normal.eye
        let a = normal.update(controls, seconds: 0.0625)
        _ = split.update(controls, seconds: 0.03125)
        let b = split.update(controls, seconds: 0.03125)
        #expect(a.eye == b.eye)
        controls.fast = true
        let high = fast.update(controls, seconds: 0.0625)
        #expect(high.eye.y - initial.y > 5 * (a.eye.y - initial.y))
        controls.direction = [0, -1, 0]
        for _ in 0..<10 { _ = fast.update(controls, seconds: 0.1) }
        #expect(fast.eye.y >= Valley.height(fast.eye.x, fast.eye.z) + 1.24)
    }

    @Test func studioRoverUsesStaticBodyAndSixWheels() throws {
        let model = try StudioScene.rover()
        let tyre = try #require(model.nodes.first { $0.name == "Rubber" }?.mesh)
        let wheels = tyre.positions.filter { $0.y < 0.85 }
        for side: Float in [-1, 1] {
            for z: Float in [-1.42, 0, 1.42] {
                #expect(wheels.contains { $0.x * side > 0.8 && abs($0.z - z) < 0.3 })
            }
        }
        #expect(model.nodes.contains { $0.name == "Rescue orange" })
    }
}
