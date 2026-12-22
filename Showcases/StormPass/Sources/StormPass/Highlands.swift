import AdaRender
import Foundation

// Sample the rendered triangles. A new analytic height at the same x,z can be several
// metres off the coarse triangles on the ravine walls.
struct HighlandSurface: Sendable {
    private let samples: [SIMD2<Float>]

    init(_ terrain: Geometry) {
        samples = terrain.vertices.map { [$0.position.y, max(0, -$0.material.w)] }
    }

    static func cover(_ p: Quad, normal: Point, shelter: Float, hollow: Float) -> Float {
        if p.y < 0.1 || (abs(p.x) < 2.45 && abs(p.z) < 184) {
            return 0
        }
        let basin = Valley.noise(p.x * 0.009, p.z * 0.014)
        let patch = Valley.noise(p.x * 0.081 + basin, p.z * 0.11)
        let slope = ramp(0.27, 0.9, normal.y)
        let moisture = 0.13 * min(1, hollow * 4) + 0.12 * shelter
        let mat = ramp(0.18, 0.81, slope * 0.63 + 0.27 * basin + 0.24 * patch + moisture)
        let drainage = ramp(0.1, 0.36, p.y) * (0.87 + 0.13 * ramp(4, 80, p.y))
        let shoulder = abs(p.z) < 184 ? ramp(2.45, 3.65, abs(p.x)) : 1
        return mat * drainage * shoulder
    }

    func sample(_ x: Float, _ z: Float) -> (height: Float, cover: Float, normal: Point) {
        let (xs, zs) = Valley.fullGrid
        let i = min(xs.count - 1, max(1, Valley.lowerBound(xs, x)))
        let j = min(zs.count - 1, max(1, Valley.lowerBound(zs, z)))
        let dx = xs[i] - xs[i - 1]
        let dz = zs[j] - zs[j - 1]
        let u = (x - xs[i - 1]) / dx
        let v = (z - zs[j - 1]) / dz
        let k = j * xs.count + i
        let a = samples[k - xs.count]
        let b = samples[k - 1]
        let near = u + v <= 1
        let c = samples[near ? k - xs.count - 1 : k]
        let value = c + (a - c) * (near ? u : 1 - v) + (b - c) * (near ? v : 1 - u)
        let gx = (near ? a.x - c.x : c.x - b.x) / dx
        let gz = (near ? b.x - c.x : c.x - a.x) / dz
        return (value.x, value.y, unit([-gx, 1, -gz]))
    }

    // RG encodes elevation in metres and BA carries the horizontal downhill vector.
    func atmosphere() -> Texture2D {
        let width = 640
        let height = 960
        var pixels = [UInt8]()
        pixels.reserveCapacity(width * height * 4)
        for j in 0..<height {
            for i in 0..<width {
                let ground = sample((Float(i) + 0.5) * 12 - 3840, (Float(j) + 0.5) * 12 - 1800)
                let h = Int(max(0, ground.height) * 56)
                pixels.append(UInt8(clamping: h >> 8))
                pixels.append(UInt8(truncatingIfNeeded: h))
                pixels.append(UInt8(clamping: Int(128 + 127 * ground.normal.x)))
                pixels.append(UInt8(clamping: Int(128 + 127 * ground.normal.z)))
            }
        }
        let image = AdaRender.Image(width: width, height: height, data: Data(pixels), format: .rgba8)
        return Texture2D(image: image)
    }

    // Tile identity is world-space. Crossings only allocate the new outer row.
    static let tileSize: Float = 9

    func tile(_ key: SIMD2<Int>) -> Geometry {
        let start = SIMD2<Float>(Float(key.x), Float(key.y)) * Self.tileSize
        var geo = Geometry()
        var rng = SequenceNoise(seed: UInt32(truncatingIfNeeded: key.x &* 73856093 ^ key.y &* 19349663 ^ 14261))
        let elevated = sample(start.x + 4.5, start.y + 4.5).height > 18
        let count = elevated ? 840 : 540
        geo.vertices.reserveCapacity(count * (elevated ? 153 : 88))
        geo.indices.reserveCapacity(count * (elevated ? 267 : 152))
        for _ in 0..<count {
            let x = start.x + rng.next() * Self.tileSize
            let z = start.y + rng.next() * Self.tileSize
            let soil = sample(x, z)
            if soil.cover < 0.18 || soil.normal.y < 0.47 || soil.height < 0.2 { continue }
            if abs(x) < 2.64 && abs(z) < 184 || MossBank.replacesGroundCover(at: x, z) { continue }
            let group = Valley.noise(x * 0.46, z * 0.46)
            let wet = soil.cover + 0.23 * group
            guard rng.next() < wet else { continue }
            let center = Point(x, soil.height, z)
            let colour = 0.51 + 0.27 * group + 0.25 * (rng.next() - 0.5)
            let size = (0.12 + 0.29 * rng.next() * wet) * (elevated ? 1.47 : 1.08)
            if rng.next() < (elevated ? 0.65 : 0.45) + 0.26 * group {
                geo.hummock(center: center, up: soil.normal, radius: size, colour: colour, rng: &rng)
            }
            if rng.next() < 0.81 - 0.17 * group {
                geo.fescue(center: center, up: soil.normal, height: 0.11 + size * 0.89, colour: colour, rng: &rng)
            }
        }
        return geo
    }
}

private extension Geometry {
    mutating func hummock(center: Point, up: Point, radius: Float, colour: Float, rng: inout SequenceNoise) {
        let first = UInt32(vertices.count)
        let tangent = unit(Point(up.y, -up.x, 0))
        let across = crossProduct(up, tangent)
        let squash = 0.61 + 0.72 * rng.next()
        let rise = radius * (0.21 + 0.24 * rng.next())
        func root(_ offset: Point) -> Float {
            center.y - (up.x * offset.x + up.z * offset.z) / up.y
        }
        func add(_ offset: Point, _ n: Point, _ height: Float) {
            vertices.append(.init(position: Quad(center + offset, 12), normal: Quad(n, root(offset)), material: [colour, height, 1, height]))
        }
        // Keep the original stream of 7 angular, radial and height samples per cushion.
        // Extra samples come from a local generator, so neighbours keep their positions.
        var contour = SequenceNoise(seed: rng.seed ^ 0xC87D3)
        for _ in 0..<21 { _ = rng.next() }
        add(up * rise, up, 1)
        let sectors = 12
        let phase = contour.next() * 6.283
        for i in 0..<sectors {
            let a = Float(i) * (2 * .pi / Float(sectors)) + contour.next() * 0.13
            let direction = tangent * cos(a) + across * (squash * sin(a))
            let fold = sin(a * 3 + phase) * 0.17 + cos(a * 5 - phase) * 0.12
            let reach = radius * (0.97 + fold + (contour.next() - 0.5) * 0.23)
            let crest = rise * (0.87 + fold * 0.37 + (contour.next() - 0.5) * 0.37)
            let rim = direction * reach
            add(rim * 0.49 + up * crest, unit(up + direction * 0.41), 0.88)
            add(rim * 0.84 + up * (crest * 0.56), unit(up + direction * 1.43), 0.53)
            add(rim - up * (radius * 0.26), unit(direction + up * 0.15), -0.23)
            let j = first + 1 + UInt32(i * 3)
            let k = first + 1 + UInt32((i + 1) % sectors * 3)
            indices.append(contentsOf: [first, j, k, j, j + 1, k, k, j + 1, k + 1])
            indices.append(contentsOf: [j + 1, j + 2, k + 1, k + 1, j + 2, k + 2])
        }
        mossTips(first: first, sectors: sectors, tangent: tangent, across: across, colour: colour, seed: rng.seed)
    }

    private mutating func mossTips(first: UInt32, sectors: Int, tangent: Point, across: Point, colour: Float, seed: UInt32) {
        var fibres = SequenceNoise(seed: seed ^ 0xC0A57)
        for i in 0..<sectors {
            let j = Int(first) + 1 + i * 3
            let k = Int(first) + 1 + (i + 1) % sectors * 3
            for index in 0..<8 {
                let sample = index % 4
                // Three adjoining triangles carry the fibres down the rounded shoulder.
                let a = vertices[sample == 0 ? Int(first) : (sample == 1 ? j : k)]
                let b = vertices[sample == 0 ? j : j + 1]
                let c = vertices[sample < 2 ? k : k + 1]
                let rim = 0.08 + 0.92 * fibres.next()
                let u = rim * fibres.next()
                let v = rim - u
                let base = a.position * (1 - rim) + b.position * u + c.position * v
                let axis = a.normal * (1 - rim) + b.normal * u + c.normal * v
                let normal = unit(Point(axis.x, axis.y, axis.z))
                let foot = Point(base.x, base.y, base.z) - normal * 0.002
                let angle = fibres.next() * 6.283
                let tilt = tangent * cos(angle) + across * sin(angle)
                let half = unit(crossProduct(normal, tilt)) * (0.0027 + 0.0033 * fibres.next())
                let length = 0.011 + 0.032 * fibres.next()
                let tip = foot + (normal + 0.42 * tilt) * length
                let tint = colour + (fibres.next() - 0.5) * 0.39
                let start = UInt32(vertices.count)
                for point in [foot - half, foot + half, tip] {
                    let end: Float = point == tip ? 1 : 0
                    vertices.append(.init(position: Quad(point, 14), normal: Quad(normal, axis.w), material: [tint, rim, 1, end]))
                }
                indices.append(contentsOf: [start, start + 1, start + 2])
            }
        }
    }

    mutating func fescue(center: Point, up: Point, height: Float, colour: Float, rng: inout SequenceNoise) {
        for _ in 0..<9 {
            let angle = rng.next() * 6.283
            let radial = Point(cos(angle), 0, sin(angle))
            let axis = Point(-radial.z, 0, radial.x)
            let spread = rng.next()
            let offset = radial * (0.22 * spread * height)
            let slope = (up * offset).sum() / up.y
            let foot = center + offset - Point(0, slope + 0.032, 0)
            let width = axis * (0.0025 + 0.0055 * rng.next())
            let end = foot + Point(-0.005, height * (1.22 - 0.82 * spread), 0) + radial * (height * spread * 0.57)
            let start = UInt32(vertices.count)
            let tint = colour + (rng.next() - 0.5) * 0.3
            let twist = radial * (0.0026 * sin(angle * 4.7))
            let curve = Point(0.024, height * (0.17 + spread * 0.12), 0) - radial * (0.15 * height)
            func add(_ point: Point, _ t: Float) {
                vertices.append(.init(position: Quad(point, 13), normal: Quad(up, foot.y), material: [tint, t, 1, 0]))
            }
            for row in 0..<4 {
                let t = Float(row) * 0.25
                let stem = foot + (end - foot) * t + curve * (t * (1 - t) * 2)
                let half = width * (1 - t * t) + twist * (t * (1 - t) * 3)
                add(stem - half, t)
                add(stem + half, t)
                let i = start + UInt32(row * 2)
                indices.append(contentsOf: [i, i + 1, i + 2])
                if row < 3 { indices.append(contentsOf: [i + 2, i + 1, i + 3]) }
            }
            add(end, 1)
        }
    }
}
