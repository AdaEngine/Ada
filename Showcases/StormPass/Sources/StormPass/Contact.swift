import Foundation

// Local x runs along the keel. The near face is cut into four pieces around
// the aperture so the actual sky and distant terrain show through it.
enum Contact {
    static let distance: Float = 6400
    static let slope: Float = 0.082
    static let center = Point(-1790, 629, distance)

    static func vessel() -> Geometry {
        var g = Geometry()
        func world(_ x: Float, _ y: Float, _ z: Float) -> Point {
            center + Point(x, y + x * slope, z - x * 0.048)
        }
        // Extrude a trapezoid with independently raked sides.
        func plate(_ left: Float, _ right: Float, _ bottom: Float, _ top: Float,
                   _ front: Float, _ depth: Float, _ tone: Float, rake: Float = 0, stern: Float = 0) {
            let paint = Quad(tone, 0, 0, 0)
            let face = [world(left, bottom, front), world(right, bottom, front),
                        world(right + rake, top, front), world(left + stern, top, front)]
            let back = face.map { $0 + Point(0, 0, depth) }
            g.quad(face[0], face[3], face[2], face[1], kind: 5, data: paint)
            g.quad(back[0], back[1], back[2], back[3], kind: 5, data: paint)
            for i in 0..<4 {
                let j = (i + 1) % 4
                g.quad(face[i], face[j], back[j], back[i], kind: 5, data: paint)
            }
        }

        plate(-2140, 1450, -184, -61, -91, 182, 0.53, rake: 240, stern: -95)
        plate(-2235, -438, -61, 58, -91, 182, 0.64, stern: -46)
        plate(390, 1690, -61, 58, -91, 182, 0.76, rake: 155)
        plate(-2281, 1845, 58, 158, -91, 182, 0.86, rake: 126, stern: -70)
        plate(-2351, 1971, 158, 177, -106, 205, 1.16, rake: 42)
        plate(-1920, 780, -284, -222, -79, 91, 0.42, rake: 106)
        plate(-1770, -493, -237, -176, 4, 195, 0.26)
        plate(-1670, 1410, -168, -149, -106, 20, 0.33, rake: 41)
        plate(-435, 389, -62, -53, -101, 190, 1.14)
        plate(-439, 389, 54, 63, -104, 189, 0.26)
        var rng = SequenceNoise()
        for i in 0..<94 {
            let x = -2070 + rng.next() * 3800
            let width = 8 + rng.next() * 96
            let height = 2 + rng.next() * 12
            if i.isMultiple(of: 3) {
                plate(x, x + width, 176, 176 + height, -62, 92, 0.82)
            } else {
                let y: Float = i.isMultiple(of: 2) ? 96 : -125
                // Keep each inset attached to the raked bow at its lower edge.
                let start = min(x, (y < 0 ? 1530 : 1860) - width)
                plate(start, start + width, y, y + height, -97, 9, rng.next() * 0.8 + 0.42)
            }
        }
        for x: Float in [565, 653, 786, 963, 1104, 1316] {
            plate(x, x + 12, 4, 13, -125, 22, 4)
        }
        return g
    }

    // A coastal flock. Model x points towards the beak, z spans the wings.
    static func flock() -> Geometry {
        var g = Geometry()
        var rng = SequenceNoise(seed: 7341)
        for bird in 0..<14 {
            let x = -738 + Float(bird) * 4.9 + rng.next() * 3
            let y = 410 + rng.next() * 19
            let z = -756 + rng.next() * 55
            let seed = Quad(x, y, z, rng.next())
            func panel(_ a: Point, _ b: Point, _ c: Point, _ d: Point) {
                g.quad(a * 1.16, b * 1.16, c * 1.16, d * 1.16, kind: 8, data: seed)
            }
            for side: Float in [-1, 1] {
                panel([0.49, 0, 0], [0.12, 0.105, 0], [-0.38, 0, 0], [0.04, -0.082, side * 0.1])
                panel([0.2, 0, 0], [0.18, 0.068, side * 0.57], [-0.12, 0.052, side * 0.57], [-0.21, 0, 0])
                panel([0.18, 0.068, side * 0.57], [-0.11, -0.03, side * 1.14],
                      [-0.19, -0.014, side * 1.06], [-0.12, 0.052, side * 0.57])
            }
            panel([-0.16, 0, -0.06], [-0.51, 0.02, -0.18], [-0.51, 0.02, 0.18], [-0.16, 0, 0.06])
        }
        return g
    }

    // One static seed per streak. The vertex shader advances each drop in
    // world space and wraps it around the eye, independently of frame rate.
    static func shower() -> Geometry {
        var g = Geometry()
        var rng = SequenceNoise()
        for _ in 0..<18500 {
            let seed = Quad(rng.next(), rng.next(), rng.next(), rng.next())
            g.quad([-1, 0, 0], [1, 0, 0], [1, 1, 0], [-1, 1, 0], kind: 6, data: seed)
        }
        return g
    }
}
