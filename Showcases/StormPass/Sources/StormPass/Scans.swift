import AdaRender
import Foundation

enum Scans {
    static func url(_ file: String) -> URL {
        Bundle.module.bundleURL.appendingPathComponent("Scans").appendingPathComponent(file)
    }

    private static func read(_ file: String) throws -> Data {
        do {
            return try Data(contentsOf: url(file))
        } catch {
            throw StormError.unavailable("Cannot load Scans/" + file + ". Keep the complete resource bundle beside StormPass.")
        }
    }

    static func materials(nordic: Bool = false) throws -> [Texture2D] {
        // Keep the four colour/normal pairs in the same order as the surface bindings.
        let names = ["rocky_gravel", "dry_river_pebbles", "lichen_rock", "moss_003"]
        var files = ["overcast.jpg"] + names.flatMap { [$0 + "_diff_1k.jpg", $0 + "_nor_gl_1k.jpg"] }
        if nordic {
            files.replaceSubrange(7...8, with: ["Nordic/tundra.jpg", "Nordic/tundra_n.jpg"])
            files += ["Nordic/coast.png", "Nordic/detail.jpg"]
        }
        return try files.map { file in
            let image = try AdaRender.Image.decode(from: read(file))
            var settings = TextureImportSettings()
            settings.purpose = .data
            settings.generateMipmaps = file != "overcast.jpg"
            settings.sampler = .init(minFilter: .linear, magFilter: .linear, mipFilter: .linear, addressModeU: .repeat, addressModeV: .repeat)
            return try Texture2D(descriptor: settings.prepare(image).descriptor)
        }
    }

    // Little-endian blocks of vertex/index counts, packed xyz and normal floats, then triangle indices.
    static func meshes(_ name: String, count: Int) throws -> [Geometry] {
        let data = try read(name + ".mesh")
        let invalid = StormError.unavailable("Damaged Storm Pass mesh: " + name)
        var offset = 0
        func word() throws -> UInt32 {
            guard offset + 4 <= data.count else { throw invalid }
            defer { offset += 4 }
            return UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
        }
        func vector(_ w: Float) throws -> Quad {
            let v = try Quad(Float(bitPattern: word()), Float(bitPattern: word()), Float(bitPattern: word()), w)
            guard v.x.isFinite && v.y.isFinite && v.z.isFinite else { throw invalid }
            return v
        }
        var result: [Geometry] = []
        for _ in 0..<count {
            let vertices = try word()
            let indices = try word()
            guard vertices > 0, indices > 0, indices.isMultiple(of: 3), Int(vertices) * 24 + Int(indices) * 4 <= data.count - offset else { throw invalid }
            var part = Geometry()
            for _ in 0..<vertices {
                part.vertices.append(try LandscapeVertex(position: vector(1), normal: vector(0), material: .zero))
            }
            for _ in 0..<indices {
                let index = try word()
                guard index < vertices else { throw invalid }
                part.indices.append(index)
            }
            result.append(part)
        }
        guard offset == data.count else { throw invalid }
        return result
    }
}

extension Geometry {
    mutating func place(_ mesh: Geometry, at center: Point, scale: Point, angle: Float, material: Quad, kind: Float = 1) {
        let start = UInt32(vertices.count)
        let c = cos(angle)
        let s = sin(angle)
        func turn(_ p: Point) -> Point { [c * p.x - s * p.z, p.y, s * p.x + c * p.z] }
        for vertex in mesh.vertices {
            let pos = vertex.position
            let n = vertex.normal
            let p = center + turn(Point(pos.x, pos.y, pos.z) * scale)
            let normal = unit(turn(Point(n.x, n.y, n.z) / scale))
            vertices.append(.init(position: Quad(p, kind), normal: Quad(normal, 0), material: material))
        }
        for i in mesh.indices { indices.append(start + i) }
    }
}
