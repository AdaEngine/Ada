import AdaEngine
import AdaRender
import Foundation

// Export the same valley in ordinary Studio materials. Scene entities are authored
// separately, so regenerating a mesh never resets edits to the scene.
enum StudioScene {
    static let snapshot = FilmFrame(time: 29)
    static let origin = Point(0, 0, snapshot.rover.z)

    static func writeModels(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func save(_ name: String, _ model: ProceduralModel) throws {
            let bytes = try GLBWriter().encode(model)
            _ = try NativeGLTFLoader().load(data: bytes, allowExternalResources: false)
            try bytes.write(to: directory.appendingPathComponent(name + ".glb"), options: .atomic)
        }
        try save("Valley", terrain())
        try save("River", water())
        try save("Rover", rover())
        try save("Contact", model(Contact.vessel(), surfaces: [
            .init(name: "Hull", baseColor: [0.105, 0.145, 0.184, 1], metallic: 0.47),
            .init(name: "Keel", baseColor: [0.04, 0.058, 0.077, 1], metallic: 0.38),
            .init(name: "Signal", emissive: [0.5, 0.75, 1])
        ]) { v in v.material.x > 3 ? 2 : (v.material.x < 0.6 ? 1 : 0) })
        let bank = try Valley.stones()
        try save("Basalt", model(bank, surfaces: [
            .init(name: "Basalt", baseColor: [0.055, 0.062, 0.075, 1]),
            .init(name: "Lichen", baseColor: [0.106, 0.137, 0.052, 1])
        ]) { v in
            guard v.position.w == 1, v.material.w > 0.21, abs(v.position.z - origin.z) < 70 else {
                return nil
            }
            return v.normal.y > 0.68 && v.material.x > 0.37 ? 1 : 0
        })
        try save("Sedges", model(
            bank,
            surfaces: [
                .init(name: "Grass", baseColor: [0.095, 0.14, 0.042, 1]),
                .init(name: "Straw", baseColor: [0.26, 0.20, 0.073, 1])
            ],
            twoSided: true
        ) { v in
            guard v.position.w == 2, abs(v.position.z - origin.z) < 40, abs(v.position.x) < 25 else {
                return nil
            }
            return v.material.y > 0.68 ? 1 : 0
        })
    }

    private static func water() -> ProceduralModel {
        var plane = ProceduralMeshData()
        plane.positions = [[-4500, 0, -1600], [-4500, 0, 9650], [4500, 0, 9650], [4500, 0, -1600]]
        plane.normals = Array(repeating: Point(0, 1, 0), count: 4)
        plane.uvs = [[0, 0], [0, 1], [1, 1], [1, 0]]
        plane.indices = [0, 1, 2, 0, 2, 3]
        let surface = ProceduralMaterial(name: "Glacial water", baseColor: [0.09, 0.204, 0.29, 1], metallic: 0.38, roughness: 0.16)
        return ProceduralModel(materials: [surface], nodes: [.init(name: "River", mesh: plane)])
    }

    private static func terrain() throws -> ProceduralModel {
        let grid = Valley.terrain(reduced: true)
        var mesh = ProceduralMeshData()
        guard let width = grid.vertices.firstIndex(where: { $0.position.z != grid.vertices.first?.position.z }), width > 1 else {
            throw StormError.unavailable("Missing floodplain rows.")
        }
        let rows = grid.vertices.count / width
        var rgba = Data(capacity: grid.vertices.count * 4)
        for (index, v) in grid.vertices.enumerated() {
            let h = v.material.x
            let x = v.position.x
            let z = v.position.z
            mesh.positions.append(Point(x, h, z) - origin)
            mesh.normals.append(Point(v.normal.x, v.normal.y, v.normal.z))
            mesh.uvs.append([(Float(index % width) + 0.5) / Float(width), (Float(index / width) + 0.5) / Float(rows)])
            let patch = Valley.noise(x / 47, z / 53)
            let detail = Valley.noise(x * 0.6, z * 0.54)
            let grass = ramp(0.52, 0.98, v.normal.y + patch * 0.32) * ramp(0.1, 0.61, h) * ramp(2, 6, abs(x))
            let gravel = Point(67, 74, 81)
            let moss = Point(99, 108, 61)
            var color = gravel + (moss - gravel) * grass
            let tone: Float = 0.94 + 0.32 * detail + 0.18 * patch
            color *= tone * (1 - 0.46 * v.material.y)
            if abs(abs(x) - 1) < 0.32 && z < origin.z { color *= 0.59 }
            rgba.append(contentsOf: [UInt8(clamping: Int(color.x)), UInt8(clamping: Int(color.y)), UInt8(clamping: Int(color.z)), 255])
        }
        mesh.indices = grid.indices
        let image = AdaRender.Image(width: width, height: rows, data: rgba)
        let stone = ProceduralMaterial(name: "Moss and gravel", baseColor: .one, roughness: 0.87, baseColorPNG: try image.pngData())
        return ProceduralModel(materials: [stone], nodes: [.init(name: "Outwash plain", mesh: mesh)])
    }

    static func rover() throws -> ProceduralModel {
        var g = Geometry.vehicle()
        let mast = try Scans.meshes("instruments", count: 1)[0]
        g.place(mast, at: .zero, scale: .one, angle: 0, material: [0.29, 0.32, 0.32, -1], kind: 3)
        for i in g.vertices.indices where g.vertices[i].position.w == 3 {
            var v = g.vertices[i]
            let wheel = Int(v.material.w)
            if wheel >= 0 {
                v.position.y += (wheel < 3 ? snapshot.left : snapshot.rightWheels)[wheel % 3]
            } else {
                v.position.y += snapshot.rover.y + v.position.z * snapshot.rover.w
                    + v.position.x * (snapshot.rightWheels.y - snapshot.left.y) * 0.45
            }
            v.position.z += origin.z
            g.vertices[i] = v
        }
        let materials: [ProceduralMaterial] = [
            .init(name: "Rubber", baseColor: [0.014, 0.021, 0.026, 1], roughness: 0.88),
            .init(name: "Steel", baseColor: [0.18, 0.21, 0.23, 1], metallic: 0.54),
            .init(name: "Rescue orange", baseColor: [0.91, 0.126, 0.012, 1], roughness: 0.36),
            .init(name: "Marker", emissive: [1, 0.13, 0.008]),
            .init(name: "Headlamp", emissive: [1, 1, 0.8])
        ]
        return model(g, surfaces: materials) { v in
            guard v.position.w == 3 else {
                return nil
            }
            if v.material.x > 2 {
                return v.material.z > 1 ? 4 : 3
            }
            if v.material.x > 0.5 {
                return 2
            }
            return v.material.x > 0.063 ? 1 : 0
        }
    }

    private static func model(
        _ geometry: Geometry,
        surfaces: [ProceduralMaterial],
        twoSided: Bool = false,
        classify: (LandscapeVertex) -> Int?
    ) -> ProceduralModel {
        var parts = Array(repeating: ProceduralMeshData(), count: surfaces.count)
        var remap = Array(repeating: [UInt32: UInt32](), count: surfaces.count)
        for t in stride(from: 0, to: geometry.indices.count, by: 3) {
            let first = geometry.vertices[Int(geometry.indices[t])]
            guard let m = classify(first) else { continue }
            let start = parts[m].indices.count
            for index in geometry.indices[t..<(t + 3)] {
                if let mapped = remap[m][index] {
                    parts[m].indices.append(mapped)
                    continue
                }
                let v = geometry.vertices[Int(index)]
                let mapped = UInt32(parts[m].positions.count)
                remap[m][index] = mapped
                parts[m].positions.append(Point(v.position.x, v.position.y, v.position.z) - origin)
                let n = Point(v.normal.x, v.normal.y, v.normal.z)
                parts[m].normals.append(n == .zero ? Point(0, 1, 0) : n)
                parts[m].uvs.append(.zero)
                parts[m].indices.append(mapped)
            }
            if twoSided {
                let reverse = Array(parts[m].indices[start...].reversed())
                parts[m].indices.append(contentsOf: reverse)
            }
        }
        var nodes: [ProceduralNode] = []
        for i in parts.indices where !parts[i].isEmpty {
            var node = ProceduralNode(name: surfaces[i].name, mesh: parts[i])
            node.material = i
            nodes.append(node)
        }
        return ProceduralModel(materials: surfaces, nodes: nodes)
    }
}
