import Foundation

typealias Point = SIMD3<Float>
typealias Quad = SIMD4<Float>

func unit(_ p: Point) -> Point {
    p / max(0.00001, sqrt((p * p).sum()))
}

func crossProduct(_ a: Point, _ b: Point) -> Point {
    Point(a.y, a.z, a.x) * Point(b.z, b.x, b.y) - Point(a.z, a.x, a.y) * Point(b.y, b.z, b.x)
}

func ramp(_ a: Float, _ b: Float, _ value: Float) -> Float {
    let t = min(1, max(0, (value - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

struct LandscapeVertex: Sendable {
    var position: Quad
    var normal: Quad
    var material: Quad
}

struct BoulderFootprint {
    let center: Point
    let radius: Float
}

struct Geometry {
    var footprints: [BoulderFootprint] = []
    var vertices: [LandscapeVertex] = []
    var indices: [UInt32] = []

    mutating func quad(_ a: Point, _ b: Point, _ c: Point, _ d: Point, kind: Float, data: Quad) {
        let start = UInt32(vertices.count)
        let normal = unit(crossProduct(b - a, d - a))
        for p in [a, b, c, d] {
            vertices.append(.init(position: Quad(p, kind), normal: Quad(normal, 0), material: data))
        }
        indices.append(contentsOf: [start, start + 1, start + 2, start, start + 2, start + 3])
    }
}

struct SequenceNoise {
    var seed: UInt32 = 7234
    mutating func next() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(seed >> 8) / 16_777_216
    }
}

enum Valley {
    private static func hash(_ x: Int, _ z: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x) &* 1_597_334_677 ^ UInt32(truncatingIfNeeded: z) &* 3_812_015_801
        h = (h ^ (h >> 16)) &* 2_246_822_519
        return Float((h ^ (h >> 13)) >> 8) / 8_388_608 - 1
    }

    static func noise(_ x: Float, _ z: Float) -> Float {
        let i = Int(floor(x))
        let j = Int(floor(z))
        let u = ramp(0, 1, x - Float(i))
        let v = ramp(0, 1, z - Float(j))
        let a = hash(i, j) * (1 - u) + hash(i + 1, j) * u
        let b = hash(i, j + 1) * (1 - u) + hash(i + 1, j + 1) * u
        return a + (b - a) * v
    }

    // Negative elevations describe the submerged bed. The route crosses diagonally at the origin.
    static func bed(_ x: Float, _ z: Float) -> Float {
        let offset = z - x * 0.76 + 4 * sin(x * 0.09)
        let rough = noise(x * 0.35, z * 0.36) * 0.073 + noise(x * 0.11, z * 0.08) * 0.15
        let shore = ramp(23, 53, abs(offset) + 4 * noise(x * 0.15, z * 0.12))
        return -0.22 + 0.72 * shore + rough + 0.15 * sin(z * 0.06) * shore
    }

    // Each branch has its own meander and discharge. Share the valley bend,
    // but let gravel islands pinch and reconnect neighbouring channels.
    private static func floodplain(_ x: Float, _ z: Float, across: Float) -> Float {
        let bank = 8 * ramp(450, 810, abs(across))
        if abs(across) > 810 {
            return bank + 1.13
        }
        let flow = across + 69 * sin(z * 0.0044) + 22 * noise(x * 0.012, z * 0.007)
        var shore: Float = 100
        for branch in -4...4 {
            let i = Float(branch)
            let distance = flow - i * 103
            if abs(distance) > 235 { continue }
            let bend = noise(3.71 * i + 0.32, z * 0.0032 + i)
            let cut = sin(z * (0.008 + i * 0.0007) + i * 2.4)
            let width: Float = branch == 0 ? 59 : 20 + 15 * noise(i * 5 + 2.7, z * 0.0024)
            let offset = distance + 112 * bend + 29 * cut
            shore = min(shore, abs(offset) - width)
        }
        let shoals = 0.115 * noise(x * 0.035, z * 0.027) + 0.15 * noise(x * 0.009, z * 0.006)
        return min(1.13, shore * 0.032) + shoals * (1 - ramp(615, 810, abs(across))) + bank
    }

    // The stone shelves share one profile with tyre contact and the visible road grid.
    static func roadRise(_ x: Float, _ z: Float) -> Float {
        guard abs(x) < 3.6 && z > -104 && z < -31 else {
            return 0
        }
        let edge = (1 - ramp(1.47, 3.6, abs(x))) * ramp(-104, -93, z) * (1 - ramp(-43, -31, z))
        let twist = z + 0.37 * x + 0.18 * noise(x * 1.2, z * 0.88)
        let band = floor((twist + 112) / 4.65)
        let along = twist + 112 - (band + 0.5) * 4.65
        let center = 1.08 * sin(band * 4.18)
        let lateral = (x - center) * 0.46
        let span = along * (0.78 + 0.26 * noise(x * 0.35, band))
        let slab = 1 - ramp(0.13, 1, span * span + lateral * lateral)
        let chips = noise(x * 1.71, z * 1.51)
        let ridge = 0.184 + 0.052 * noise(band, x * 0.41) + 0.036 * chips
        let ripple = 0.036 * noise(x * 0.73, z * 0.94) + 0.018 * chips
        return edge * (slab * ridge + ripple)
    }

    static func height(_ x: Float, _ z: Float) -> Float {
        let radius = sqrt(x * x + 0.09 * z * z)
        let ford = bed(x, z) + roadRise(x, z)
        if radius < 55 && abs(x) < 10 {
            return ford
        }
        // Let a side channel approach the ford while keeping the wheel path intact.
        let creek = abs(abs(x) - 39 - 13 * sin(z * 0.049 + x * 0.023) - 7 * noise(x / 33, z / 32))
        let bank = ramp(0, 12, creek) * 1.25 - 0.51 + 0.11 * noise(x / 5, z / 6)
        let verge = ford + (min(ford, bank) - ford) * ramp(10, 21, abs(x))
        if radius < 55 {
            return verge
        }
        let warp = noise(x * 0.0014, z * 0.001) * 185 + 48 * noise(x * 0.006, z * 0.004)
        let axis = 280 * sin(z * 0.0012) - 0.066 * z
        let across = x - axis + warp
        let plain = floodplain(x, z, across: across)
        let sea = ramp(7000, 9000, z)
        let edge = abs(across) - 910 - 295 * sin(z * 0.0022)
        let rock = noise(x / 125, z / 118) + 0.43 * noise(x / 53, z / 49) + 0.19 * noise(x / 21, z / 19)
        // Long, staggered lava beds. Only the talus follows the full drainage warp.
        // Narrow warped steps made vertical ribs all the way up the old cliff.
        let ledge = noise(x / 461 + 0.6, z / 538) * 112
        let base = abs(x - axis) - 910 - 295 * sin(z * 0.0022)
        let shoulder = base + warp * 0.37 + ledge + rock * 21
        let scree = 265 * ramp(-270, 460, edge + 48 * rock)
        let promontory = noise(x / 256, z / 310) * 79
        let scarp = ramp(226, 493 + promontory, shoulder)
        let wall = scree + (248 + 0.49 * ledge) * (0.59 * scarp + 0.41 * ramp(0.28, 0.82, scarp))
        let upper = shoulder + 1.36 * promontory - ledge * 0.87
        let layers = 178 * ramp(499, 728, upper) + 174 * ramp(776, 1060, upper - promontory)
        let crest = 0.86 + 0.25 * noise(x / 1060, z / 780) + 0.021 * rock
        let ledges = noise(x / 44 + 0.4 * rock, z / 58) + 0.42 * noise(x / 23, z / 24)
        let outcrop = (wall + layers) * crest + (14 * rock + 12 * ledges) * ramp(-340, 140, shoulder)
        let foothills = (305 + 20 * rock) * ramp(-200, 820, edge)
        let mountain = (x > 0 ? outcrop : 0.31 * outcrop + 0.53 * foothills) * (1 - sea)
        let dx = (x + 830) / 580
        let dz = (z + 896) / 393
        let spur = (442 + 9 * rock) * ramp(1, 0, dx * dx + dz * dz)
        let dunes = (21 + 9 * rock) * ramp(110, 510, radius) * ramp(409, 706, abs(across))
        let coast = (plain + dunes) * (1 - sea) - 4 * sea
        let landscape = verge + (coast - verge) * ramp(55, 152, radius) + mountain * ramp(0.23, 1.3, dx * dx + dz * dz) + spur
        let lip = 1 - ramp(46, 156, max(abs(x + 692), abs(z + 865)))
        if abs(x + 680) > 360 || abs(z + 875) > 870 {
            return landscape
        }
        let turf = 419 - (x + 682) * 0.49 - (z + 875) * 0.018
        let folds = 0.54 * noise(x * 0.137, z * 0.18) + 0.18 * noise(x * 0.48, z * 0.48)
        let shelf = landscape + (turf + folds - landscape) * lip
        let edgeDistance = (x + 682) + (z + 875) * (2.0 / 3.0) + folds * 3
        let face = ramp(6, 90, edgeDistance) * (1 - ramp(91, 304, edgeDistance))
        return shelf - face * max(0, shelf - 112) * ramp(360, 92, abs(x + 680)) * ramp(870, 656, abs(z + 875))
    }

    // Nonuniform spacing keeps the entire coast stitched to the detailed corridor without LOD seams.
    private static func axis(_ lo: Float, _ hi: Float, detail: Float, step: Float, reduced: Bool) -> [Float] {
        func side(_ end: Float) -> [Float] {
            var a: [Float] = []
            var t: Float = 0
            let spacing: Float = reduced ? 13 : 10.5
            while t < end {
                t += min(spacing + max(0, t - 1200) * (reduced ? 0.012 : 0.009), step + max(0, t - detail) * 0.041)
                a.append(t)
            }
            return a
        }
        return side(lo).reversed().map { -$0 } + [0] + side(hi)
    }

    static func lowerBound(_ axis: [Float], _ value: Float) -> Int {
        var lo = 0
        var hi = axis.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if axis[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    // Bake short contact shadows into the existing terrain buffer at load time.
    private static func shadeGround(_ geo: inout Geometry, xs: [Float], zs: [Float], rocks: [BoulderFootprint]) {
        for rock in rocks {
            let r = rock.radius * 1.56
            let x = rock.center.x + r * 0.11
            let z = rock.center.z - r * 0.14
            let cols = lowerBound(xs, x - r)..<lowerBound(xs, x + r)
            for j in lowerBound(zs, z - r)..<lowerBound(zs, z + r) {
                for i in cols {
                    let k = j * xs.count + i
                    let dx = (xs[i] - x) / r
                    let dz = (zs[j] - z) / r
                    let shade = 1 - ramp(0.06, 1, dx * dx + dz * dz)
                    geo.vertices[k].material.z = max(geo.vertices[k].material.z, shade)
                }
            }
        }
    }

    static let fullGrid = coordinates(reduced: false)

    private static func coordinates(reduced: Bool) -> (xs: [Float], zs: [Float]) {
        var xs = axis(7600, 7600, detail: 23, step: reduced ? 2 : 0.25, reduced: reduced)
        if !reduced {
            // Support the shoulders and floor of each wheel rut.
            let edges: [Float] = [0.625, 0.82, 1.18, 1.375]
            xs += edges + edges.map { -$0 }
            xs.sort()
        }
        var zs = axis(1700, 15200, detail: 160, step: reduced ? 3 : 0.55, reduced: reduced)
        if !reduced {
            // Refine only the section the camera skims. Keep the grid stitched.
            xs.removeAll { (-727 ... -653).contains($0) }
            zs.removeAll { (-906 ... -824).contains($0) }
            xs += (-727 ... -653).map { Float($0) }
            zs += (-906 ... -824).map { Float($0) }
            // Densify just the approach rows. Keep the same stitched grid across both tyre tracks.
            zs += (-102 ... -34).flatMap { [Float($0) + 0.18, Float($0) + 0.54] }.filter { candidate in
                !zs.contains { abs($0 - candidate) < 0.08 }
            }
            xs.sort()
            zs.sort()
        }
        return (xs, zs)
    }

    // The continuous field can dip below a coarse triangle on a steep slope.
    static func flightFloor(_ x: Float, _ z: Float) -> Float {
        let (xs, zs) = fullGrid
        let i = min(xs.count - 1, max(1, lowerBound(xs, x)))
        let j = min(zs.count - 1, max(1, lowerBound(zs, z)))
        let u = (x - xs[i - 1]) / (xs[i] - xs[i - 1])
        let v = (z - zs[j - 1]) / (zs[j] - zs[j - 1])
        let right = max(0, height(xs[i], zs[j - 1]))
        let far = max(0, height(xs[i - 1], zs[j]))
        let mesh: Float
        if u + v <= 1 {
            mesh = (1 - u - v) * max(0, height(xs[i - 1], zs[j - 1])) + u * right + v * far
        } else {
            mesh = (u + v - 1) * max(0, height(xs[i], zs[j])) + (1 - v) * right + (1 - u) * far
        }
        return max(height(x, z), mesh)
    }

    static func terrain(reduced: Bool = false, rocks: [BoulderFootprint] = []) -> Geometry {
        let (xs, zs) = reduced ? coordinates(reduced: true) : fullGrid
        let stride = xs.count
        var geo = Geometry()
        geo.vertices.reserveCapacity(xs.count * zs.count)
        geo.indices.reserveCapacity(xs.count * zs.count * 6)
        for z in zs {
            for x in xs {
                let h = height(x, z)
                geo.vertices.append(.init(position: [x, max(0, h), z, 0], normal: .zero, material: [h, 0, 0, ramp(0.018, 0.089, roadRise(x, z))]))
            }
        }
        for j in zs.indices {
            for i in xs.indices {
                let k = j * stride + i
                let l = k - (i == 0 ? 0 : 1)
                let r = k + (i == stride - 1 ? 0 : 1)
                let u = k - (j == 0 ? 0 : stride)
                let d = k + (j == zs.count - 1 ? 0 : stride)
                let dx = geo.vertices[r].position - geo.vertices[l].position
                let dz = geo.vertices[d].position - geo.vertices[u].position
                let normal = unit(Point(-dx.y / dx.x, 1, -dz.y / dz.z))
                var shelter: Float = 0
                for span in [2, 6, 16] where i > span && j + span < zs.count {
                    let neighbor = geo.vertices[k + span * stride - span].position
                    let here = geo.vertices[k].position
                    let slope = (neighbor.y - here.y) / (neighbor.z - here.z + here.x - neighbor.x)
                    shelter = max(shelter, ramp(0.095, 0.36, slope))
                }
                geo.vertices[k].material.y = shelter
                let hollow = (geo.vertices[u].position.y + geo.vertices[d].position.y - 2 * geo.vertices[k].position.y) / dz.z
                geo.vertices[k].normal = Quad(normal, min(1, max(0, hollow)))
                // Signed channel. Exposed road shelves are positive and wet growth is negative.
                if geo.vertices[k].material.w == 0 {
                    let p = geo.vertices[k].position
                    geo.vertices[k].material.w = -HighlandSurface.cover(p, normal: normal, shelter: shelter, hollow: hollow)
                }
                if i > 0 && j > 0 {
                    let a = UInt32(k)
                    let b = UInt32(u)
                    geo.indices.append(contentsOf: [b - 1, a - 1, b, b, a - 1, a])
                }
            }
        }
        shadeGround(&geo, xs: xs, zs: zs, rocks: rocks)
        return geo
    }

    static func cliffs(_ geo: inout Geometry) throws {
        let cliff = try Scans.meshes("coastal_cliff_02", count: 1)[0]
        var rng = SequenceNoise()
        for i in 0..<184 {
            let sign: Float = i.isMultiple(of: 3) ? -1 : 1
            let z = -490 + rng.next() * 5700
            let x = sign * (640 + 230 * rng.next() + 295 * sin(z * 0.0022)) + 155 * sin(z * 0.001)
            let h = height(x, z)
            if h < 20 { continue }
            let size = 59 + 130 * rng.next()
            let angle = sign * 1.57 + (rng.next() - 0.5) * 0.65
            let scale = Point(size, size * (0.8 + rng.next()), size * 1.45)
            let first = geo.vertices.count
            geo.place(cliff, at: [x, h - 0.16 * size, z], scale: scale, angle: angle, material: [rng.next(), 0.6, 0, size])
            // The scan is an open coastal face. Sink its edges into the host ridge.
            for j in first..<geo.vertices.count {
                let v = geo.vertices[j].position
                let base = max(0, height(v.x, v.z))
                let exposure = ramp(0, 60, base) * ramp(1, 0.58, abs(v.z - z) / size)
                geo.vertices[j].position.y = min(v.y, base + exposure * size * 0.19 - 2)
            }
        }
    }

    // A clump shares one root and colour. Outward blades bend more than the centre.
    private static func tuft(_ geo: inout Geometry, _ rng: inout SequenceNoise, at root: Point, length: Float, emit: Bool = true) {
        let straw = rng.next()
        for _ in 0..<12 {
            let angle = rng.next() * 6.283
            let spread = rng.next()
            let radial = Point(cos(angle), 0, sin(angle)) * spread * length
            let base = root + radial * 0.54
            let bend = radial * 0.61 + Point(0.16, 0.71 - spread * 0.4 + rng.next() * 0.48, 0.03) * length
            let width = Point(0.005 + rng.next() * 0.012, 0, 0.014 * sin(angle))
            let tip = base + bend + Point(0.037, 0, 0)
            let paint = Quad(base.y, straw, rng.next(), length)
            if !emit { continue }
            if root.y > 350 {
                // Sample a quadratic arc. Even the most horizontal blades have a rising tip.
                let angle2 = angle * 2.45 + straw * 5.1
                let cross = Point(cos(angle2), 0, sin(angle2))
                let blade = cross * (0.0017 + 0.39 * width.x)
                let turn = Point(-cross.z, 0, cross.x) * (width.x * 0.21)
                let reach = Point(bend.x, 0, bend.z) * 0.71
                let lift = max(length * 0.43, bend.y * 0.91)
                var last = base
                var half = blade
                for segment in 1...5 {
                    let t = Float(segment) * 0.2
                    let rise = lift * t * (1 + spread * 0.61 * (1 - t))
                    let drift = Point(0.048, 0, 0.017) * t
                    let stem = base + reach * (t * t) + Point(0, rise, 0) + drift
                    let span = blade * (1 - t * t * 0.985) + turn * (4 * t * (1 - t))
                    geo.quad(last - half, last + half, stem + span, stem - span, kind: 2, data: paint)
                    half = span
                    last = stem
                }
            } else {
                geo.quad(base - width, base + width, tip + width * 0.09, tip - width * 0.09, kind: 2, data: paint)
            }
        }
    }

    static func grassyRidge() throws -> Geometry {
        let rocks = try Scans.meshes("rock_moss_set_01", count: 12)
        var geo = Geometry()
        var rng = SequenceNoise(seed: 941)
        for i in 0..<17000 {
            let x = -715 + rng.next() * 41
            let z = -880 + rng.next() * 54
            let field = noise(x * 0.23, z * 0.27) + noise(x * 0.74, z * 0.58) * 0.35
            let h = height(x, z)
            if h < 389 || (x + 682) + (z + 875) * (2.0 / 3.0) > 10 { continue }
            if field > -0.66 {
                let root = Point(x, h - 0.13, z)
                tuft(&geo, &rng, at: root, length: 0.35 + 0.39 * rng.next() + field * 0.12)
            } else if i.isMultiple(of: 7) && (x + 682) + (z + 875) * (2.0 / 3.0) < 3 {
                let size = 0.24 + pow(rng.next(), 3) * 1.65
                geo.footprints.append(.init(center: Point(x, h, z), radius: size))
                geo.place(
                    rocks[6 + i % 6],
                    at: [x, h - size * 0.14, z],
                    scale: Point(1.3, 0.77, 1) * size,
                    angle: rng.next() * 6,
                    material: [rng.next(), 0, 0, size],
                    kind: 1
                )
            }
        }
        // Embed loose blocks along the cut edge. Keep smaller fragments beside each block.
        for anchor in [Point(-685, 1.19, -865), Point(-692, 1.43, -854), Point(-699, 1.25, -845)] {
            for j in 0..<8 {
                let x = anchor.x + (rng.next() - 0.54) * 3.25
                let z = anchor.z + (rng.next() - 0.5) * 3.7
                let size = anchor.y * (j == 0 ? 1 : 0.24 + 0.45 * rng.next())
                let center = Point(x, height(x, z) - size * 0.04, z)
                geo.footprints.append(.init(center: center, radius: size))
                geo.place(
                    rocks[6 + j % 6],
                    at: center,
                    scale: Point(1.11, 0.91, 1) * size,
                    angle: rng.next() * 6,
                    material: [rng.next(), 0, 0, size]
                )
            }
        }
        return geo
    }

    static func stones(reflecting: Bool = false, detailedBank: Bool = false) throws -> Geometry {
        let rocks = try Scans.meshes("rock_moss_set_01", count: 12)
        var geo = Geometry()
        var rng = SequenceNoise()
        var grass = SequenceNoise(seed: 54937)
        for i in 0..<12600 {
            let z = rng.next() * 355 - 172
            let side: Float = i.isMultiple(of: 2) ? 1 : -1
            let x = side * (2.3 + pow(rng.next(), 1.8) * 75)
            let h = height(x, z)
            let size = (0.03 + pow(rng.next(), 5) * min(2.55, abs(x) * 0.103)) * (0.7 + 0.55 * noise(x / 5, z / 5))
            if h < -0.1 && (size < 0.64 || abs(x) < 5) { continue }
            let base = Point(x, h - size * 0.24, z)
            let cover = noise(x * 0.17, z * 0.23)
            if !reflecting && h > 0.19 && size < 0.8 && cover > -0.52 {
                for _ in 0..<(cover > 0.48 ? 4 : 3) {
                    let px = x + (grass.next() - 0.5) * 1.39
                    let pz = z + (grass.next() - 0.5) * 1.39
                    let root = Point(px, height(px, pz) - 0.066, pz)
                    if abs(px) < 2.38 || root.y < 0.09 { continue }
                    let length = 0.26 + grass.next() * 0.42 + cover * 0.14
                    // The hand-planted bank replaces coarse blades. Preserve the seed downstream.
                    let replaced = detailedBank && MossBank.replacesGroundCover(at: px, pz)
                    tuft(&geo, &grass, at: root, length: length, emit: !replaced)
                }
            }
            if i.isMultiple(of: 5) && h > 0.28 {
                for _ in 0..<6 {
                    let root = base + Point(rng.next() - 0.5, 0, rng.next() - 0.5) * 0.33
                    let tip = root + Point(rng.next() * 0.22, rng.next() * 0.29 + 0.12, rng.next() * 0.16 - 0.08)
                    if reflecting || root.y < 0.09 { continue }
                    geo.quad(root, root + Point(0.019, 0, 0), tip + Point(0.003, 0, 0), tip, kind: 2, data: Quad(root.y, 0, 0, 0))
                }
            }
            let scale = Point(1.0, 0.65 + rng.next(), 0.55 + rng.next()) * size
            let shift = rng.next() * 6
            let data = Quad(rng.next(), rng.next(), rng.next(), size)
            let variant = Int(rng.next() * 6) + (size > 0.37 && abs(x) < 31 ? 6 : 0)
            if reflecting && (size < 0.21 || abs(z) > 102) { continue }
            // Replace open low-detail pebbles only after consuming the whole placement seed.
            if detailedBank && size < 0.19 && MossBank.replacesGroundCover(at: x, z) { continue }
            let center = base + Point(0, size * 0.31, 0)
            if !reflecting && size > 0.19 { geo.footprints.append(.init(center: center, radius: size)) }
            geo.place(rocks[reflecting ? variant % 6 : variant], at: center, scale: scale, angle: shift, material: data)
        }
        return geo
    }
}
