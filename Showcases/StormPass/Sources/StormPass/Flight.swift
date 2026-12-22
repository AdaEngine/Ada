import AdaEngine
import Foundation

struct FlightControls {
    var direction = Point.zero
    var look = SIMD2<Float>.zero
    var fast = false
    var pause = false
    var preset: Float?
    var reset = false
    var focused = true

    init() {}

    @MainActor
    init(_ input: Input, focused: Bool) {
        self.focused = focused
        guard focused else {
            return
        }
        func axis(_ a: KeyCode, _ b: KeyCode) -> Float {
            (input.isKeyPressed(a) ? 1 : 0) - (input.isKeyPressed(b) ? 1 : 0)
        }
        direction = [axis(.d, .a), axis(.e, .q), axis(.w, .s)]
        fast = input.isKeyPressed(.shift)
        pause = input.isKeyPressed(.space)
        reset = input.isKeyPressed(.r)
        if input.isKeyPressed(.num1) { preset = 8 }
        if input.isKeyPressed(.num2) { preset = 36 }
        if input.isKeyPressed(.num3) { preset = 57 }
        if input.isKeyPressed(.num4) { preset = MossBank.time }
        if input.isKeyPressed(.num5) { preset = FilmFrame.wheelView }
        if input.isMouseButtonPressed(.right) {
            let delta = input.getMouseDelta()
            look = [delta.x, delta.y]
        }
    }
}

struct Flight {
    private(set) var time: Float = 8
    private(set) var paused = false
    private(set) var eye = Point.zero
    private(set) var pitch: Float = 0
    private var yaw: Float = 0
    private var previous = FlightControls()
    private var home: Float = 8

    init() { jump(to: home) }

    private mutating func jump(to seconds: Float) {
        home = seconds
        time = seconds
        let shot = FilmFrame(time: time)
        eye = Point(shot.eye.x, shot.eye.y, shot.eye.z)
        var direction = Point(shot.forward.x, shot.forward.y, shot.forward.z)
        if seconds == 8 {
            // Keep the original ridge bookmark independent of the new dolly path.
            eye = [-682, max(423.77, Valley.flightFloor(-682, -875) + 3.2), -875]
            direction = unit([0.203, -0.146, 1])
        } else if seconds == MossBank.time {
            eye.y = Valley.flightFloor(eye.x, eye.z) + 1.25
            direction = unit(MossBank.center - eye)
        } else if seconds == FilmFrame.wheelView {
            eye.y = Valley.flightFloor(eye.x, eye.z) + 1.25
            direction = unit(Point(-1, shot.left.z + 0.6, shot.rover.z + 1.42) - eye)
        }
        pitch = Foundation.asin(direction.y)
        yaw = Foundation.atan2(direction.x, direction.z)
    }

    private var right: Point { Point(Foundation.cos(yaw), 0, -Foundation.sin(yaw)) }

    private var forward: Point {
        [Foundation.sin(yaw) * Foundation.cos(pitch), Foundation.sin(pitch), Foundation.cos(yaw) * Foundation.cos(pitch)]
    }

    mutating func update(_ controls: FlightControls, seconds: Float) -> FilmFrame {
        defer { previous = controls }
        guard controls.focused else {
            return frame
        }
        let dt = min(0.1, max(0, seconds))
        if controls.pause && !previous.pause { paused.toggle() }
        if let preset = controls.preset, preset != previous.preset {
            jump(to: preset)
        } else if controls.reset && !previous.reset {
            jump(to: home)
        } else if !paused {
            time = (time + dt).truncatingRemainder(dividingBy: 60)
        }
        yaw += controls.look.x * 0.003
        pitch = min(1.54, max(-1.54, pitch - controls.look.y * 0.003))
        let axis = controls.direction
        if axis != .zero {
            let motion = right * axis.x + Point(0, axis.y, 0) + forward * axis.z
            eye += unit(motion) * dt * (controls.fast ? 180 : 14)
            eye.x = min(3200, max(-3200, eye.x))
            eye.z = min(7800, max(-1450, eye.z))
            eye.y = min(2600, max(1.25, Valley.flightFloor(eye.x, eye.z) + 1.25, eye.y))
        }
        return frame
    }

    var frame: FilmFrame {
        var result = FilmFrame(time: time)
        result.eye = Quad(eye, time)
        result.right = Quad(right, 0)
        result.up = Quad(crossProduct(forward, right), 1)
        result.forward = Quad(forward, 0.52)
        return result
    }
}
