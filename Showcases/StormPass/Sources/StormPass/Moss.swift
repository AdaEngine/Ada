import Foundation

enum MossBank {
    static let time: Float = 16
    static let center = Point(3.43, 0.4, -132.15)

    static func replacesGroundCover(at x: Float, _ z: Float) -> Bool {
        abs(x - center.x) < 1.5 && abs(z - center.z) < 1.4
    }

    static func visible(from eye: Quad) -> Bool {
        let offset = Point(eye.x, eye.y, eye.z) - center
        return (offset * offset).sum() < 140 * 140
    }

    // Work along and across the bank, in metres. The opening faces the wheel tracks.
    private static let across = Point(0.82, 0, 0.572)
    private static let inward = Point(-across.z, 0, across.x)

    private static func bed(_ x: Float, _ z: Float) -> Point {
        var p = Point(4.36, 0, -132.74) + across * x + inward * z
        p.y = Valley.flightFloor(p.x, p.z)
        return p
    }

    static func build() throws -> Geometry {
        try build(nordic: Nordic.load())
    }

    static func build(nordic: Nordic?) throws -> Geometry {
        let rocks = try Scans.meshes("rock_moss_set_01", count: 12)
        var patch = Geometry()
        var rng = SequenceNoise(seed: 71952)

        // Interlocking lava shelves. Their exposed sides break up the softer cover.
        let shelves: [Quad] = [
            [-1.22, 1.65, 0.73, 0.81], [-0.71, 1.59, 0.54, 0.68],
            [-0.92, 0.97, 0.41, 0.74], [-0.51, 1.08, 0.31, 0.69],
            [-0.26, 1.69, 0.39, 1.18], [0.07, 1.82, 0.32, 0.57],
            [0.36, 1.89, 0.21, 0.57], [0.89, 1.72, 0.34, 0.52],
            [1.32, 1.43, 0.49, 0.74], [-0.21, 0.81, 0.19, 0.73],
            [-0.04, 1.26, 0.15, 0.5], [0.72, 0.92, 0.22, 0.66],
            [-1.16, 2.28, 0.73, 1.52], [-0.73, 2.03, 0.47, 1.28],
            [-0.39, 1.53, 0.35, 1.51], [0.79, 1.28, 0.2, 0.89],
            [-0.59, 0.87, 0.245, 1.41], [0.23, 1.96, 0.27, 0.94]
        ]
        for (i, shelf) in shelves.enumerated() {
            let at = bed(shelf.x, shelf.y)
            let r = shelf.z
            let size = Point(r, shelf.w * r, r * 0.76)
            let offset = Point(0, r * (shelf.w > 1 ? 0.32 : 0.12), 0)
            patch.place(rocks[6 + i % 6], at: at + offset, scale: size, angle: rng.next() * 6.28, material: [rng.next(), 0, -1, r])
            patch.footprints.append(.init(center: at, radius: r))
        }
        for i in 0..<590 {
            let x = rng.next() * 2.45 - 1.22
            let z = 0.55 + rng.next() * 1.9
            let size = 0.005 + pow(rng.next(), 4) * 0.049
            let rock = Point(size, 0.7 * size, size * 0.8)
            patch.place(rocks[i % 6], at: bed(x, z), scale: rock, angle: rng.next() * 6.28, material: [rng.next(), 0, -1, size])
        }

        // Centre across, depth, width and height above the gravel for each hummock.
        let cover: [Quad] = [
            [-1.23, 1.56, 0.58, 0.56], [-0.8, 1.72, 0.42, 0.33], [-0.56, 1.37, 0.37, 0.25],
            [-0.83, 1.05, 0.38, 0.28], [-0.61, 0.84, 0.2, 0.145], [-0.27, 1.4, 0.24, 0.24],
            [-0.41, 1.03, 0.23, 0.155], [-0.22, 0.81, 0.15, 0.12], [0.03, 1.74, 0.31, 0.19],
            [-0.24, 1.94, 0.32, 0.21], [0.18, 1.63, 0.17, 0.14], [0.32, 1.85, 0.15, 0.13],
            [0.84, 1.64, 0.23, 0.17], [1.21, 1.56, 0.41, 0.33], [0.87, 0.93, 0.22, 0.16],
            [-0.06, 1.24, 0.115, 0.09], [-0.04, 0.75, 0.08, 0.06], [0.57, 0.74, 0.08, 0.055]
        ]
        for mound in cover {
            let at = bed(mound.x, mound.y)
            let radii = Point(mound.z, mound.w, mound.z * (0.62 + 0.31 * rng.next()))
            patch.cushion(at: at, radii: radii, rng: &rng)
        }
        for _ in 0..<52 {
            let x = rng.next() * 1.3 - 1.14
            let z = 0.62 + rng.next() * 1.08
            let r = 0.032 + rng.next() * 0.124
            let radii = Point(r, r * (0.32 + rng.next() * 0.51), r * 0.68)
            patch.cushion(at: bed(x, z), radii: radii, rng: &rng)
        }
        for point in [Point(-0.32, 1.03, 0.265), Point(0.18, 1.56, 0.235), Point(0.77, 1.45, 0.22), Point(-0.1, 0.83, 0.13)] {
            patch.rosette(at: bed(point.x, point.y), size: point.z, rng: &rng)
        }
        for clump in [Point(-0.27, 0.95, 0.19), Point(0.36, 1.72, 0.21), Point(0.66, 1.03, 0.13), Point(-0.69, 1.18, 0.32)] {
            patch.sedge(at: bed(clump.x, clump.y), length: clump.z, rng: &rng)
        }
        if let nordic {
            // Reserve the gap between the two fans for the truck and the reflection.
            let groups: [Quad] = [
                [4, -0.85, 1.77, 0.39], [5, 1.13, 1.54, 0.41],
                [6, 0.33, 0.64, 0.39], [7, -0.66, 0.89, 0.29],
                [3, -0.38, 0.87, 1.24], [3, 0.67, 1.08, 1.03],
                [2, -0.22, 0.76, 1.44], [2, 0.56, 1.02, 0.91],
                [1, -0.84, 1.12, 0.89], [1, 0.85, 1.17, 0.76],
                [0, -0.37, 1.08, 1.19], [0, 0.31, 1.38, 1.04],
                [0, 0.76, 0.83, 1.09], [0, -0.54, 0.71, 0.94]
            ]
            for group in groups {
                let stone = group.x >= 4
                let base = bed(group.y, group.z) - Point(0, stone ? 0.012 : 0.009, 0)
                nordic.plant(Int(group.x), into: &patch, at: base, scale: group.w, rng: &rng)
            }
        }
        return patch
    }
}

// The bank has three local surface codes after the flock. 9 is the cushion,
// 10 is a fine shoot and 11 is a folded leaf. They share the opaque depth pass.
private extension Geometry {
    mutating func cushion(at base: Point, radii: Point, rng: inout SequenceNoise) {
        let sectors = radii.x < 0.16 ? 14 : 32
        let rings = sectors / 2
        let start = vertices.count
        let tint = 0.23 + 0.52 * rng.next()
        let phase = rng.next() * 6.28
        let offset = Point(0, -0.024, 0)
        for row in 0...rings {
            let angle = Float(row) / Float(rings) * 1.94
            let height = cos(angle)
            for column in 0..<sectors {
                let azimuth = Float(column) / Float(sectors) * 2 * Float.pi
                let axis = Point(cos(azimuth) * sin(angle), height, sin(azimuth) * sin(angle))
                let sample = base + axis * radii
                let folds = Valley.noise(sample.x * 9, sample.z * 9)
                let lobes = sin(azimuth * 5 + phase + height * 2) * sin(angle)
                let relief = 1 + 0.225 * folds + 0.105 * lobes + 0.125 * Valley.noise(sample.x * 29, sample.z * 29)
                var p = base + offset + axis * radii * relief
                p.y += radii.y * sin(angle) * (0.23 + 0.14 * lobes)
                if row == rings { p.y = base.y - 0.04 }
                let normal = unit(axis / radii)
                let data = Quad(tint, height, relief, 0)
                vertices.append(.init(position: Quad(p, 9), normal: Quad(normal, 0), material: data))
            }
        }
        for row in 0..<rings {
            for column in 0..<sectors {
                let first = start + row * sectors
                let a = first + column
                let b = first + (column + 1) % sectors
                if row != 0 { tuftTriangle(a, b, a + sectors, rng: &rng) }
                tuftTriangle(b, b + sectors, a + sectors, rng: &rng)
            }
        }
    }

    // Scatter by triangle area. The roots follow the exact mesh even under overhanging lips.
    mutating func tuftTriangle(_ i: Int, _ j: Int, _ k: Int, rng: inout SequenceNoise) {
        indices.append(contentsOf: [UInt32(i), UInt32(j), UInt32(k)])
        let vertex = vertices[i]
        let normal = vertex.normal
        let axis = Point(normal.x, normal.y, normal.z)
        if axis.y < -0.16 {
            return
        }
        let a = vertex.position
        let ab = vertices[j].position - a
        let ac = vertices[k].position - a
        let area = crossProduct(Point(ab.x, ab.y, ab.z), Point(ac.x, ac.y, ac.z))
        let count = Int(sqrt((area * area).sum()) * 7150 + rng.next())
        for _ in 0..<count {
            let u = rng.next()
            let v = rng.next()
            let point = a + ab * (u + v > 1 ? 1 - u : u) + ac * (u + v > 1 ? 1 - v : v)
            let root = Point(point.x, point.y, point.z)
            let angle = rng.next() * 6.28
            let length = 0.006 + 0.016 * rng.next()
            let drift = Point(cos(angle), 0, sin(angle))
            let lean = axis * 0.75 + drift * 0.73 + Point(0.17, axis.y * 0.42 - 0.22, 0)
            let width = unit(crossProduct(lean, drift)) * (0.0007 + 0.00115 * rng.next())
            let tip = root + lean * length
            let start = UInt32(vertices.count)
            var data = vertex.material
            data.w = rng.next()
            vertices.append(.init(position: Quad(root - width, 10), normal: normal, material: data))
            vertices.append(.init(position: Quad(root + width, 10), normal: normal, material: data))
            data.w += 1
            vertices.append(.init(position: Quad(tip, 10), normal: normal, material: data))
            indices.append(contentsOf: [start, start + 1, start + 2])
        }
    }

    mutating func sedge(at base: Point, length: Float, rng: inout SequenceNoise) {
        for _ in 0..<45 {
            let angle = rng.next() * 6.28
            let direction = Point(cos(angle), 0, sin(angle))
            let width = Point(-direction.z, 0, direction.x) * (0.0006 + rng.next() * 0.0012)
            let root = base + direction * rng.next() * 0.036 - Point(0, 0.009, 0)
            let size = length * (0.76 + 0.68 * rng.next())
            let splay = rng.next()
            let data = Quad(root.y, rng.next(), rng.next(), size)
            var last = root
            for i in 1...6 {
                let t = Float(i) / 6
                let h = t * (1.32 - splay * t * 1.08)
                let end = root + (direction * (splay * t * 0.84) + Point(0, h, 0)) * size
                let left = width * (1.18 - t)
                let right = width * (1.01 - t)
                quad(last - left, last + left, end + right, end - right, kind: 2, data: data)
                last = end
            }
        }
    }

    mutating func rosette(at base: Point, size: Float, rng: inout SequenceNoise) {
        for leaf in 0..<13 {
            let angle = Float(leaf) * 2.4 + rng.next() * 0.44
            let radial = Point(cos(angle), 0, sin(angle))
            let side = Point(-radial.z, 0, radial.x)
            let splay = Float(leaf) / 14
            let length = size * (0.78 + rng.next() * 0.42)
            let first = UInt32(vertices.count)
            for step in 0...9 {
                let t = Float(step) / 9
                let width = length * (0.012 * (1 - t) + 0.048 * sin(t * Float.pi))
                let height = length * t * (1.29 - splay * t * 1.1)
                let p = base + radial * (length * t * (0.21 + splay * 0.68)) + Point(0, height, 0)
                for edge: Float in [-1, 0, 1] {
                    let pos = p + side * (edge * width) + Point(0, abs(edge) * width * 0.41, 0)
                    let n = unit(-radial * (1.29 - 2.2 * t * splay) + Point(0, 0.21 + splay * 0.68, 0) - side * edge * 0.46)
                    vertices.append(.init(position: Quad(pos, 11), normal: Quad(n, 0), material: [edge, t, splay, base.y]))
                }
                if step == 0 { continue }
                for edge in 0...1 {
                    let a = first + UInt32((step - 1) * 3 + edge)
                    indices.append(contentsOf: [a, a + 1, a + 3, a + 3, a + 1, a + 4])
                }
            }
        }
    }
}
