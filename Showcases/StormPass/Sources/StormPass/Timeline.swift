import Foundation

enum Shot: String, CaseIterable {
    case full, aerial, chase

    var start: Double { self == .chase ? 15 : 0 }
    var end: Double { self == .aerial ? 15 : 60 }

    var duration: Double { end - start }

    func time(_ elapsed: Double) -> Double {
        start + elapsed.truncatingRemainder(dividingBy: duration)
    }
}

// Shared CPU/GPU frame layout. Each axle uses the same height field as the landscape.
struct FilmFrame: Sendable {
    static let wheelView: Float = 26

    var eye: Quad
    var right: Quad
    var aspect: Float {
        get { right.w }
        set { right.w = newValue }
    }
    var up: Quad
    var forward: Quad
    let rover: Quad
    let left: Quad
    let rightWheels: Quad
    // Rain intensity, accumulated wetness, hull visibility and running lights.
    let contact: Quad
    // Approach deposits, exit deposits, water film, and rain runoff.
    let dirt: Quad

    init(time t: Float) {
        contact = [
            ramp(42, 45.7, t) * (1 - 0.83 * ramp(48, 54, t)),
            ramp(42, 47, t), ramp(49.8, 54, t), ramp(49, 50.9, t)
        ]
        let rinse = ramp(30, 35, t)
        let wash = ramp(44, 51, t)
        dirt = [
            ramp(15, 29.7, t) * (1 - 0.92 * rinse),
            ramp(41, 47, t) * (1 - 0.38 * wash) + 0.24 * ramp(51, 59, t),
            max(rinse * (1 - ramp(39, 45, t)), max(contact.x, contact.y)),
            wash
        ]
        let z = (t - 36) * 6
        func contacts(_ x: Float, _ z: Float) -> Point {
            Point(Valley.height(x, z - 1.42), Valley.height(x, z), Valley.height(x, z + 1.42))
        }
        let a = contacts(-1, z)
        let b = contacts(1, z)
        // Lag and one damped return sampled in distance, so arbitrary seeks agree with playback.
        func axleMean(_ position: Float) -> Point {
            (contacts(-1, position) + contacts(1, position)) * 0.5
        }
        let near = axleMean(z - 0.36)
        let lag = axleMean(z - 0.86)
        let settle = axleMean(z - 1.74)
        let sprung = (a + b) * 0.115 + near * 0.57 + lag * 0.44 - settle * 0.24
        let lift = sprung.sum() / 3
        let lean = (b - a).sum() * 0.11 + (b.y - a.y) * 0.12
        left = Quad(a, lean)
        rightWheels = Quad(b, 0)
        rover = [0, lift, z, (sprung.z - sprung.x) / 2.84]
        let origin: Point
        let focus: Point
        let lens: Float
        if t < 6 {
            origin = [-736 + 5.2 * t, 510 - 3.7 * t, -899 + 6.1 * t]
            focus = origin + Point(0.237 - t * 0.006, -0.212, 1)
            lens = 0.389
        } else if t < 15 {
            // Dolly along the contour instead of diving hundreds of metres to the road.
            let beat = t - 6
            let x = -692 + 1.52 * beat
            let depth = -865 - 2.21 * beat
            let y = 419 - (x + 682) * 0.49 - (depth + 875) * 0.018 + 2.13
            origin = [x, max(y, Valley.flightFloor(x, depth) + 1.46), depth]
            focus = origin + Point(0.04 + 0.033 * beat, -0.22 + 0.012 * beat, 1)
            lens = 0.38
        } else if t < 18 {
            let track = t - 15
            origin = [4.52 - track * 0.156, 0.66, -132.78 + track * 0.042]
            let yaw = -0.704 + track * 0.076
            let tilt = ramp(0, 2.85, track)
            focus = origin + Point(sin(yaw), -0.032 - tilt * 0.169, cos(yaw))
            lens = 0.409 - 0.084 * tilt
        } else if t >= 24 && t < 30 {
            let move = ramp(24, 30, t)
            let x: Float = -1.98 + 0.21 * move
            let depth = z - 0.8 + 0.53 * move
            let height = 0.89 + lift - 0.48 * lean + 0.08 * sin(t * 0.94)
            origin = [x, max(height, Valley.flightFloor(x, depth) + 0.48), depth]
            focus = origin + Point(0.21, -0.144 + 0.25 * rover.w, 1)
            lens = 0.456
        } else {
            let alongside = ramp(25, 36, t)
            let pull = ramp(40, 60, t)
            let swing = 0.31 - alongside * 0.77 + pull * 0.32
            let reveal = ramp(42, 54, t)
            let pause = ramp(42, 46, t) * (1 - ramp(46, 54, t))
            let range = 15 + 2.8 * cos(t * 0.45) + 13 * alongside + 34 * pull - 13 * reveal + 16 * pause
            let x = range * sin(swing) * (1 - reveal) - 0.54 * reveal
            let depth = z - range * (cos(swing) * (1 - reveal) + reveal)
            let y = (1.42 + 0.95 * (1 - alongside) + 13 * pull) * (1 - reveal) + 3.55 * reveal + pause * 1.5
            let chase = Point(x, max(y, Valley.height(x, depth) + 1.2), depth)
            let bank = Point(-range * 0.225, 1.24 + lift + 0.045 * range, z + 1.5 + 6 * pull)
            let horizon = chase + Point(-0.19, 0.06, 1) * range
            let target = bank + (horizon - bank) * reveal
            origin = chase
            focus = target
            lens = 0.37 - 0.04 * reveal
        }
        let f = unit(focus - origin)
        let r = unit(crossProduct([0, 1, 0], f))
        eye = Quad(origin, t)
        right = Quad(r, 0)
        up = Quad(crossProduct(f, r), 0)
        forward = Quad(f, lens)
    }
}
