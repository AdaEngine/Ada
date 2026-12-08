@testable import AdaAssets
import Foundation
import Math
import Testing

/// Specification 013, data-model.md `MeshSurfaceData`.
@Suite("Mesh surface data")
struct MeshSurfaceDataTests {
    /// Two flat quads side by side: the left one red, the right one a green emitter.
    private struct Quads {
        let positions: [Vector3] = [
            [-2, 0, -1], [0, 0, -1], [0, 0, 1], [-2, 0, 1],
            [0, 0, -1], [2, 0, -1], [2, 0, 1], [0, 0, 1]
        ]
        let textureCoordinates: [Vector2] = [[0, 0], [1, 0], [1, 1], [0, 1], [0, 0], [1, 0], [1, 1], [0, 1]]
        let indices: [UInt32] = [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7]
        var parts: [MeshSurfacePart] = [
            MeshSurfacePart(firstIndex: 0, indexCount: 6, colour: [1, 0, 0, 1]),
            MeshSurfacePart(firstIndex: 6, indexCount: 6, colour: [0, 1, 0, 1], emission: [0, 4, 0])
        ]
    }

    private func build(_ quads: Quads = Quads()) throws -> MeshSurfaceData {
        try MeshSurfaceDataBuilder.build(
            positions: quads.positions, textureCoordinates: quads.textureCoordinates, indices: quads.indices, parts: quads.parts
        )
    }

    private func texel(_ data: MeshSurfaceData, _ point: Vector3) -> (colour: UInt32, emission: UInt32) {
        let grid = (point - data.minimum) / data.voxelSize
        let x = min(max(Int(grid.x), 0), data.resolution.x - 1)
        let y = min(max(Int(grid.y), 0), data.resolution.y - 1)
        let z = min(max(Int(grid.z), 0), data.resolution.z - 1)
        let index = x + data.resolution.x * (y + data.resolution.y * z)
        return (data.colour[index], data.emission[index])
    }

    @Test
    func builtDataStaysWithinTheFormatLimits() throws {
        let data = try build()
        for axis in [data.resolution.x, data.resolution.y, data.resolution.z] {
            #expect((MeshSurfaceData.minimumResolution...MeshSurfaceData.maximumResolution).contains(axis))
        }
        #expect(data.colour.count == data.voxelCount && data.emission.count == data.voxelCount)
        #expect(data.encoded().count <= MeshSurfaceData.maximumFileSize)
        #expect(data.byteCount <= MeshSurfaceData.maximumSharedBytes)
        #expect(data.minimum.x < -2 && data.minimum.z < -1)
    }

    @Test
    func voxelsTakeTheColourAndEmissionOfTheNearestSurface() throws {
        let data = try build()
        let red = texel(data, [-1, 0, 0])
        #expect(red.colour & 0xFF == 255 && (red.colour >> 8) & 0xFF == 0)
        #expect(red.emission == 0)
        let green = texel(data, [1, 0, 0])
        #expect(green.colour & 0xFF == 0 && (green.colour >> 8) & 0xFF == 255)
        // Colour (0, 1, 0) at strength 4 of 16 is a quarter of the alpha range.
        #expect((green.emission >> 8) & 0xFF == 255)
        #expect(abs(Int((green.emission >> 24) & 0xFF) - 64) <= 1)
    }

    @Test
    func thumbnailVariesColourAcrossASurface() throws {
        var quads = Quads()
        // Left half black, right half white, along u.
        let thumbnail = try #require(ColourThumbnail(
            width: 2, height: 1, texels: [0xFF00_0000, 0xFFFF_FFFF], isSRGB: false
        ))
        quads.parts[0].thumbnail = thumbnail
        let data = try build(quads)
        let nearU0 = texel(data, [-1.8, 0, 0])
        let nearU1 = texel(data, [-0.2, 0, 0])
        #expect(nearU0.colour & 0xFF == 0)
        #expect(nearU1.colour & 0xFF == 255)
    }

    @Test
    func sRGBThumbnailsAreDecodedToLinear() throws {
        let thumbnail = try #require(ColourThumbnail(width: 1, height: 1, texels: [0xFF80_8080], isSRGB: true))
        let linear = thumbnail.linear(at: [0.5, 0.5])
        #expect(abs(linear.x - 0.2158) < 0.002)
        #expect(linear.w == 1)
        #expect(ColourThumbnail(width: 17, height: 1, texels: [UInt32](repeating: 0, count: 17), isSRGB: false) == nil)
        #expect(ColourThumbnail(width: 2, height: 2, texels: [0], isSRGB: false) == nil)
    }

    @Test
    func keyFollowsGeometryMaterialsAndThumbnails() throws {
        let base = try build()
        #expect(try build().key == base.key)
        var recoloured = Quads()
        recoloured.parts[0].colour = [0, 0, 1, 1]
        #expect(try build(recoloured).key != base.key)
        var textured = Quads()
        textured.parts[0].thumbnail = ColourThumbnail(width: 1, height: 1, texels: [0xFFFF_FFFF], isSRGB: false)
        #expect(try build(textured).key != base.key)
        let moved = Quads()
        let shifted = try MeshSurfaceDataBuilder.build(
            positions: moved.positions.map { Vector3($0.x, $0.y + 1, $0.z) },
            textureCoordinates: moved.textureCoordinates,
            indices: moved.indices,
            parts: moved.parts
        )
        #expect(shifted.key != base.key)
    }

    @Test
    func rejectsInvalidGeometryAndParts() {
        let quads = Quads()
        #expect(throws: MeshSurfaceDataError.invalidGeometry) {
            try MeshSurfaceDataBuilder.build(positions: [], textureCoordinates: [], indices: [], parts: [])
        }
        #expect(throws: MeshSurfaceDataError.invalidParts) {
            try MeshSurfaceDataBuilder.build(
                positions: quads.positions,
                textureCoordinates: quads.textureCoordinates,
                indices: quads.indices,
                parts: [MeshSurfacePart(firstIndex: 0, indexCount: 600)]
            )
        }
        #expect(throws: MeshSurfaceDataError.invalidParts) {
            try MeshSurfaceDataBuilder.build(
                positions: quads.positions,
                textureCoordinates: quads.textureCoordinates,
                indices: quads.indices,
                parts: [MeshSurfacePart(firstIndex: 1, indexCount: 3)]
            )
        }
    }

    @Test
    func roundTripsAndRejectsDamagedFiles() throws {
        let data = try build()
        let valid = data.encoded()
        #expect(try MeshSurfaceData(decoding: valid) == data)
        var wrongMagic = valid
        wrongMagic[wrongMagic.startIndex] ^= 0xFF
        var wrongVersion = valid
        wrongVersion[wrongVersion.startIndex + 4] = 99
        var hugeResolution = valid
        hugeResolution[hugeResolution.startIndex + 24] = 200
        var notFiniteVoxel = valid
        notFiniteVoxel.replaceSubrange(36..<40, with: [0, 0, 0x80, 0x7F])
        let damaged: [Data] = [
            Data(), wrongMagic, wrongVersion, hugeResolution, notFiniteVoxel,
            valid.prefix(valid.count - 2), valid + Data([0, 0]),
            Data(count: MeshSurfaceData.maximumFileSize + 1)
        ]
        for file in damaged {
            #expect(throws: MeshSurfaceDataError.self) { try MeshSurfaceData(decoding: file) }
        }
    }

    @Test
    func cacheReusesDataAcrossRunsAndRebuildsAfterAMaterialChange() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("surface-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let quads = Quads()
        func load(_ quads: Quads) throws -> MeshDistanceFieldCache.SurfaceResult {
            try MeshDistanceFieldCache(directory: directory).surface(
                positions: quads.positions, textureCoordinates: quads.textureCoordinates, indices: quads.indices, parts: quads.parts
            )
        }
        let first = try load(quads)
        #expect(!first.wasCached)
        let nextRun = try load(quads)
        #expect(nextRun.wasCached)
        #expect(nextRun.surface == first.surface)
        var recoloured = quads
        recoloured.parts[0].colour = [0, 0, 1, 1]
        let changed = try load(recoloured)
        #expect(!changed.wasCached)
        #expect(changed.surface.key != first.surface.key)
        // A damaged file is rejected with a reason and rebuilt.
        let url = try #require(MeshDistanceFieldCache(directory: directory).fileURL(for: first.surface.key))
        try Data([1, 2, 3]).write(to: url)
        let repaired = try load(quads)
        #expect(!repaired.wasCached)
        #expect(repaired.rejection != nil)
        #expect(repaired.surface == first.surface)
    }
}
