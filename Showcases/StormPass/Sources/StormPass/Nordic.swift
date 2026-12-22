import Foundation

// Optional local scans. The distribution still works with just its redistributable materials.
struct Nordic {
    private var models = Array(repeating: [Geometry](), count: 8)

    static func load() throws -> Self? {
        let path = Scans.url("Nordic")
        guard FileManager.default.fileExists(atPath: path.path) else {
            return nil
        }
        return try Self(data: Data(contentsOf: path.appendingPathComponent("coast.mesh")))
    }

    init(data: Data) throws {
        let invalid = StormError.unavailable("Damaged Nordic scans. Run Tools/prepare_nordic.py again.")
        guard data.starts(with: "SPN1".utf8) else { throw invalid }
        var offset = 4
        func word() throws -> UInt32 {
            guard offset + 4 <= data.count else { throw invalid }
            defer { offset += 4 }
            return UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
        }
        func scalar() throws -> Float {
            let value = try Float(bitPattern: word())
            guard value.isFinite && abs(value) < 10 else { throw invalid }
            return value
        }
        while offset < data.count {
            let slot = try Int(word())
            let count = try Int(word())
            let indexCount = try Int(word())
            guard models.indices.contains(slot), slot != 3, count > 0, indexCount > 0, indexCount.isMultiple(of: 3),
                  count * 32 + indexCount * 4 <= data.count - offset else { throw invalid }
            var part = Geometry()
            for _ in 0..<count {
                let position = try Quad(scalar(), scalar(), scalar(), 1)
                let normal = try Quad(scalar(), scalar(), scalar(), 0)
                let uv = try Quad(scalar(), scalar(), Float(slot), 0)
                guard (0...1).contains(uv.x), (0...1).contains(uv.y) else { throw invalid }
                part.vertices.append(.init(position: position, normal: normal, material: uv))
            }
            for _ in 0..<indexCount {
                let index = try word()
                guard index < count else { throw invalid }
                part.indices.append(index)
            }
            models[slot].append(part)
        }
        models[3] = [Self.fern()]
        guard models.allSatisfy({ !$0.isEmpty }) else { throw invalid }
    }

    // The fern is an opacity sheet of two individual fronds, each bent away from the crown.
    private static func fern() -> Geometry {
        var fern = Geometry()
        for leaf in 0..<7 {
            let angle = Float(leaf) * 2.4
            let axis = Point(cos(angle), 0, sin(angle))
            let side = Point(-axis.z, 0, axis.x)
            let reach = 0.19 + Float(leaf % 3) * 0.038
            for row in 0...8 {
                let t = Float(row) / 8
                let h = t * (0.53 - 0.34 * t - Float(leaf % 3) * 0.038)
                let center = axis * (t * t * reach) + Point(0, h, 0)
                for edge in 0...1 {
                    let u = (Float(leaf % 2) + Float(edge)) * 0.5
                    let p = center + side * ((Float(edge) - 0.55) * 0.164)
                    let i = UInt32(fern.vertices.count)
                    fern.vertices.append(.init(position: Quad(p, 1), normal: Quad(axis + Point(0, t, 0), 0), material: [u, 1 - t, 3, 0]))
                    if row > 0 && edge == 1 { fern.indices.append(contentsOf: [i - 3, i - 2, i, i - 3, i, i - 1]) }
                }
            }
        }
        return fern
    }

    func plant(
        _ slot: Int,
        into geo: inout Geometry,
        at anchor: Point,
        scale: Float,
        rng: inout SequenceNoise,
        normal: Point = [0, 1, 0],
        tiled: Bool = false
    ) {
        let variants = models[slot]
        let mesh = variants[min(variants.count - 1, Int(rng.next() * Float(variants.count)))]
        let start = UInt32(geo.vertices.count)
        let angle = rng.next() * 6.283
        let up = slot < 4 ? unit(normal + Point(0, 1.7, 0)) : normal
        let x = unit(crossProduct(up, [sin(angle), 0, cos(angle)]))
        let z = crossProduct(x, up)
        func turn(_ q: Quad) -> Point { x * q.x + up * q.y + z * q.z }
        for vertex in mesh.vertices {
            var delta = turn(vertex.position) * scale
            if slot < 4 {
                // Fit each root to the tangent plane without flattening the upper leaves.
                let distance = (delta * normal).sum()
                let base = vertex.position.y * scale
                delta.y += (base - distance) * (1 - ramp(0, 0.19, base)) / normal.y
            }
            let p = anchor + delta
            var material = vertex.material
            material.w = ramp(0, 0.26, vertex.position.y * scale)
            let floor = anchor.y - (delta.x * normal.x + delta.z * normal.z) / normal.y
            geo.vertices.append(.init(position: Quad(p, tiled ? 16 : 15), normal: Quad(unit(turn(vertex.normal)), floor), material: material))
        }
        for i in mesh.indices { geo.indices.append(start + i) }
    }

    func scatter(_ key: SIMD2<Int>, on field: HighlandSurface, into geo: inout Geometry) {
        var rng = SequenceNoise(seed: UInt32(truncatingIfNeeded: key.x &* 31183 ^ key.y &* 97279 ^ 91241))
        for _ in 0..<118 {
            let x = (Float(key.x) + rng.next()) * HighlandSurface.tileSize
            let z = (Float(key.y) + rng.next()) * HighlandSurface.tileSize
            let ground = field.sample(x, z)
            if ground.height < 0.22 || ground.normal.y < 0.57 || ground.cover < 0.23 { continue }
            if abs(x) < 3.14 && abs(z) < 185 || MossBank.replacesGroundCover(at: x, z) { continue }
            let wet = Valley.noise(x * 0.61, z * 0.55)
            if rng.next() > ground.cover + wet * 0.31 { continue }
            let which = rng.next()
            let slot: Int
            let scale: Float
            let sink: Float
            if which < 0.032 && abs(x) > 5 {
                slot = 4 + Int(rng.next() * 3.99)
                scale = 0.23 + rng.next() * 0.49
                sink = (slot < 6 ? 0.18 : 0.022) * scale
            } else {
                slot = which < 0.08 ? 3 : (which < 0.26 ? 2 : (which < 0.71 ? 1 : 0))
                scale = (0.83 + rng.next() * 0.91) * (slot == 1 ? 0.69 : 1.19)
                sink = 0.022
            }
            plant(slot, into: &geo, at: [x, ground.height - sink, z], scale: scale, rng: &rng, normal: ground.normal, tiled: true)
        }
    }
}
