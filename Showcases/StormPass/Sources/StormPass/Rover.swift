import Foundation

// normal.w identifies the finish. material.w remains the axle index used by the projection.
private enum Finish: Int {
    case panel, bevel, rubber, tread, rim, nut, hub, fastener, wornTread
}

extension Geometry {
    private mutating func face(
        _ a: Point, _ b: Point, _ c: Point, _ d: Point, _ outward: Point, _ data: Quad, _ finish: Finish
    ) {
        let start = UInt32(vertices.count)
        let n = unit(crossProduct(b - a, d - a))
        let flip = (n * outward).sum() < 0
        let normal = Quad(flip ? -n : n, Float(finish.rawValue))
        for p in [a, b, c, d] {
            vertices.append(.init(position: Quad(p, 3), normal: normal, material: data))
        }
        let order: [UInt32] = flip ? [0, 2, 1, 0, 3, 2] : [0, 1, 2, 0, 2, 3]
        for offset in order { indices.append(start + offset) }
    }

    private mutating func panel(_ center: Point, _ size: Point, _ paint: Point) {
        let half = size * 0.5
        let cut = min(0.009, half.min() * 0.26)
        let core = half - Point(repeating: cut)
        let data = Quad(paint, -1)
        for axis in 0..<3 {
            var a = Point.zero
            var b = Point.zero
            var c = Point.zero
            a[axis] = 1
            b[(axis + 1) % 3] = 1
            c[(axis + 2) % 3] = 1
            for sign: Float in [-1, 1] {
                let outward = a * sign
                let p = center + half * outward
                let u = core * b
                let v = core * c
                face(p - u - v, p + u - v, p + u + v, p - u + v, outward, data, .panel)
                for edge: Float in [-1, 1] {
                    let q = p + u * edge
                    let other = q + (b * edge - outward) * cut
                    face(q - v, q + v, other + v, other - v, outward, data, .bevel)
                }
            }
        }
        for i in 0..<8 {
            let sign = Point(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? -1 : 1, i & 4 == 0 ? -1 : 1)
            let p = center + core * sign
            let a = p + Point(sign.x * cut, 0, 0)
            let b = p + Point(0, sign.y * cut, 0)
            let c = p + Point(0, 0, sign.z * cut)
            let start = UInt32(vertices.count)
            for vertex in [a, b, c] {
                vertices.append(.init(position: Quad(vertex, 3), normal: Quad(unit(sign), Float(Finish.bevel.rawValue)), material: data))
            }
            indices.append(contentsOf: [start, start + 1, start + 2])
        }
    }

    private mutating func stud(_ center: Point, radius: Float, axle: Float = -1) {
        let side: Float = center.x < 0 ? -1 : 1
        let out = Point(side, 0, 0)
        let data = Quad(0.21, 0.225, 0.23, axle)
        let finish: Finish = axle < 0 ? .fastener : .nut
        let rise = radius * (axle < 0 ? 0.42 : 0.86)
        let end = center + out * rise
        for i in 0..<6 {
            let t = Float(i) * .pi / 3
            let u = Point(0, cos(t), sin(t)) * radius
            let v = Point(0, cos(t + .pi / 3), sin(t + .pi / 3)) * radius
            let a = center + out * (rise * 0.71)
            face(center + u, center + v, a + v, a + u, u, data, finish)
            face(a + u, a + v, end + v * 0.82, end + u * 0.82, u, data, finish)
            if i.isMultiple(of: 2) {
                let w = Point(0, cos(t + 2 * .pi / 3), sin(t + 2 * .pi / 3)) * radius
                face(end, end + u * 0.82, end + v * 0.82, end + w * 0.82, out, data, finish)
            }
        }
    }

    private mutating func wheel(_ center: Point, _ axle: Float) {
        let side: Float = center.x < 0 ? -1 : 1
        let rubber = Point(0.02, 0.022, 0.024)
        let steel = Point(0.17, 0.183, 0.19)
        // Axial offset and radius in metres. Break the normal at each material boundary.
        func shell(_ section: [SIMD2<Float>], _ finish: Finish, _ color: Point) {
            let first = UInt32(vertices.count)
            for i in section.indices {
                let delta = section[min(i + 1, section.count - 1)] - section[max(i - 1, 0)]
                let slope = delta / Foundation.hypot(delta.x, delta.y)
                for j in 0..<96 {
                    let angle = Float(j) * .pi / 48
                    let radial = Point(0, cos(angle), sin(angle))
                    let offset = Point(side * section[i].x, 0, 0) + radial * section[i].y
                    let n = Point(-side * slope.y, 0, 0) + radial * slope.x
                    vertices.append(.init(position: Quad(center + offset, 3), normal: Quad(n, Float(finish.rawValue)), material: Quad(color, axle)))
                    guard i > 0 else { continue }
                    let a = first + UInt32((i - 1) * 96 + j)
                    let b = first + UInt32((i - 1) * 96 + (j + 1) % 96)
                    if section[i - 1].y > 0 { indices.append(contentsOf: [a, b, b + 96]) }
                    if section[i].y > 0 { indices.append(contentsOf: [a, b + 96, a + 96]) }
                }
            }
        }
        let profile: [SIMD2<Float>] = [
            [-0.18, 0], [-0.18, 0.28], [-0.213, 0.38], [-0.207, 0.439], [-0.17, 0.483],
            [-0.148, 0.492], [0.148, 0.492], [0.168, 0.487], [0.186, 0.475], [0.2, 0.46],
            [0.212, 0.441], [0.223, 0.413], [0.228, 0.39], [0.23, 0.36], [0.226, 0.333],
            [0.219, 0.312], [0.208, 0.29], [0.202, 0.276]
        ]
        shell(profile, .rubber, rubber)
        shell([[0.202, 0.276], [0.221, 0.275], [0.227, 0.27], [0.227, 0.237], [0.22, 0.231], [0.194, 0.228]], .rim, steel)
        shell([[0.194, 0.228], [0.187, 0.217], [0.187, 0.148], [0.201, 0.138], [0.232, 0.134], [0.244, 0.122], [0.244, 0]], .hub, steel * 0.51)
        for j in 0..<8 {
            let t = Float(j) * .pi / 4
            stud(center + Point(0.187 * side, 0.183 * cos(t), 0.183 * sin(t)), radius: 0.027, axle: axle)
        }
        for i in 0..<32 {
            for edge: Float in [-1, 1] {
                tread(center, axle: axle, edge: edge, angle: Float(i) * .pi / 16 + edge * 0.029, rubber: rubber)
            }
        }
    }

    private mutating func tread(_ center: Point, axle: Float, edge: Float, angle: Float, rubber: Point) {
        let data = Quad(rubber, axle)
        func ring(_ u: Float, _ v: Float, _ radius: Float) -> Point {
            let t = angle + u * 0.093 + v
            return center + Point(edge * (0.008 + 0.184 * u), cos(t) * radius, sin(t) * radius)
        }
        func course(_ inset: Float, _ arc: Float, _ radius: Float) -> [Point] {
            [ring(inset, -arc, radius), ring(1 - inset, -arc, radius), ring(1 - inset, arc, radius), ring(inset, arc, radius)]
        }
        // Seat each lug inside the flat carcass. Its outer wing follows the shoulder.
        let foot = [
            ring(0, -0.076, 0.478), ring(0.74, -0.076, 0.478),
            ring(0.74, 0.076, 0.478), ring(0, 0.076, 0.478)
        ]
        let wing = course(0, 0.071, 0.504)
        let shoulder = course(0.032, 0.062, 0.529)
        let top = course(0.07, 0.048, 0.54)
        let radial = Point(0, cos(angle + 0.047), sin(angle + 0.047))
        face(top[0], top[1], top[2], top[3], radial, data, .tread)
        let middle = center + Point(0.1 * edge, 0, 0) + radial * 0.502
        for i in 0..<4 {
            let j = (i + 1) % 4
            let out = (shoulder[i] + shoulder[j]) * 0.5 - middle
            face(foot[i], foot[j], wing[j], wing[i], out, data, .tread)
            face(wing[i], wing[j], shoulder[j], shoulder[i], out, data, .tread)
            face(shoulder[i], shoulder[j], top[j], top[i], out, data, .wornTread)
        }
    }

    // Radial normals shade the rim separately from the lens-facing centre.
    private mutating func waterSpray(noise: inout SequenceNoise) {
        for _ in 0..<1150 {
            let size = 0.003 + pow(noise.next(), 4) * 0.016
            let data = Quad(noise.next(), noise.next(), noise.next(), noise.next())
            let base = UInt32(vertices.count)
            let height = size * (1.14 + 0.55 * data.y)
            vertices.append(.init(position: [0, 0, 0, 4], normal: [0, 0, 1, 0], material: data))
            for i in 0..<8 {
                let angle = Float(i) * .pi / 4
                let u = cos(angle)
                let v = sin(angle)
                let location = Quad(size * u, height * v, 0, 4)
                vertices.append(.init(position: location, normal: [u, v, 0, 0], material: data))
                indices.append(contentsOf: [base, base + 1 + UInt32(i), base + 1 + UInt32((i + 1) % 8)])
            }
        }
    }

    private mutating func fender(side: Float, z: Float, dark: Point, orange: Point, steel: Point) {
        // Leave room for the tyre crown when a single axle climbs a rock step.
        let underside: Float = 1.322
        let thickness: Float = 0.09
        let top = underside + thickness
        panel([side * 0.99, underside + thickness / 2, z], [0.49, thickness, 1.24], dark)
        for pitch: Float in [-0.52, -0.26, 0, 0.26, 0.52] {
            stud([side * 1.235, top - 0.042, z + pitch], radius: 0.011)
            stud([side * 1.02, top + 0.091, z + pitch], radius: 0.009)
        }
        panel([side * 0.96, top + 0.065, z], [0.12, 0.14, 1.12], orange)
        panel([side * 1.03, top + 0.055, z + 0.35], [0.05, 0.05, 0.21], steel)
        panel([side * 0.85, 1.63, z], [0.045, 0.06, 1.28], steel)
    }

    static func vehicle() -> Geometry {
        var g = Geometry()
        let orange = Point(0.74, 0.142, 0.019)
        let steel = Point(0.074, 0.09, 0.10)
        let dark = Point(0.014, 0.021, 0.026)
        g.panel([0, 0.67, 0], [1.52, 0.48, 3.8], dark)
        // Keep the full-width deck above the travel envelope of the tyres.
        g.panel([0, 1.10, 0], [1.55, 0.45, 4.24], steel)
        g.panel([0, 1.45, 0], [1.84, 0.27, 4.08], orange)
        g.panel([0, 1.62, 0.87], [1.71, 0.13, 1.98], orange * 0.9)
        g.panel([0, 1.26, -2.05], [1.4, 0.36, 0.11], dark)
        for k in -7...7 {
            g.panel([Float(k) * 0.073, 1.26, -2.116], [0.021, 0.31, 0.04], steel)
        }
        for side: Float in [-1, 1] {
            for z: Float in [-1.96, -1.45, -0.75, -0.67, -0.08, 0.67, 0.75, 1.45, 1.96] {
                for y: Float in [0.943, 1.264] {
                    g.stud([side * 0.775, y, z], radius: 0.012)
                }
                g.stud([side * 0.92, 1.567, z], radius: 0.009)
            }
            for i in 0..<3 {
                let z = Float(i - 1) * 1.42
                g.wheel([side, 0.54, z], Float(i) + (side > 0 ? 3 : 0))
                g.fender(side: side, z: z, dark: dark, orange: orange, steel: steel)
            }
            g.panel([side * 0.76, 1.34, -2.09], [0.23, 0.082, 0.075], [2.5, 0.036, 0.006])
            g.panel([side * 0.65, 1.42, 2.06], [0.35, 0.11, 0.065], [2.7, 2.25, 1.5])
            g.panel([side * 0.48, 1.65, -0.83], [0.71, 0.17, 1.41], steel)
            for k in 0..<9 {
                g.panel([side * 0.48, 1.74, -1.4 + Float(k) * 0.14], [0.66, 0.035, 0.062], dark)
            }
        }
        g.panel([0.58, 2.31, -0.75], [0.027, 1.54, 0.027], dark)
        g.panel([-0.44, 1.78, -0.92], [0.22, 0.32, 0.22], dark)
        g.panel([-0.44, 2.01, -0.92], [0.18, 0.15, 0.18], [9, 3, 0.25])
        g.panel([0, 1.83, 0.96], [0.52, 0.33, 0.5], steel)
        g.panel([0, 1.91, 0.96], [0.57, 0.1, 0.52], dark)
        var noise = SequenceNoise()
        // Stable emission seeds for each of the six contact patches.
        for axle in 0..<6 {
            for _ in 0..<88 {
                let size = 0.006 + pow(noise.next(), 3) * 0.023
                let seed = Quad(noise.next(), noise.next(), noise.next(), Float(axle))
                let x = Point(size, 0, 0)
                let y = Point(0.26, 0.72, 0) * size
                let z = Point(0, 0.12, 0.73 + seed.x * 0.6) * size
                let ring = [x, z, -x * 0.76, -z]
                for i in ring.indices {
                    let a = ring[i]
                    let b = ring[(i + 1) % 4]
                    g.quad(a, y, b, -y, kind: 7, data: seed)
                }
            }
        }
        g.waterSpray(noise: &noise)
        for side: Float in [-1, 1] {
            for j in -2...2 {
                let x = Float(j) * 0.27
                g.panel([x, 0.89, side * 1.94], [0.12, 0.24, 0.16], steel)
            }
            g.panel([0, 0.79, side * 2.08], [1.81, 0.115, 0.13], steel)
            g.panel([side * 0.73, 1.07, -2.16], [0.23, 0.067, 0.044], Point(0.9, 0.27, 0.06))
            for j in -1...1 {
                g.panel([side * 0.77, 1.325, Float(j) * 1.42], [0.07, 0.09, 1.31], orange)
            }
        }
        return g
    }
}
