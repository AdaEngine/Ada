@testable import AdaCorePipelines
@testable import AdaECS
import AdaUtils
import Math
import Testing

/// The probe grid and its resources, specification 014, data-model.md "Probe grid" and "Probe light".
@Suite("Screen probes")
struct ScreenProbes3DTests {
    private static let fullHD = SizeInt(width: 1920, height: 1080)

    @Test("One regular probe per 16x16 render pixels, rounding up")
    func tilesCoverTheRenderSize() throws {
        let grid = try #require(ScreenProbeGrid3D(renderSize: Self.fullHD))
        // data-model.md: 120 x 68 = 8,160 tiles at 1920x1080.
        #expect(grid.tiles == SizeInt(width: 120, height: 68))
        #expect(grid.tileCount == 8_160)
        #expect(try #require(ScreenProbeGrid3D(renderSize: SizeInt(width: 17, height: 16))).tiles == SizeInt(width: 2, height: 1))
        #expect(try #require(ScreenProbeGrid3D(renderSize: SizeInt(width: 1, height: 1))).tileCount == 1)
    }

    @Test("A view without pixels has no grid")
    func emptyViewsAllocateNothing() {
        #expect(ScreenProbeGrid3D(renderSize: SizeInt(width: 0, height: 1080)) == nil)
        #expect(ScreenProbeGrid3D(renderSize: SizeInt(width: 1920, height: 0)) == nil)
    }

    @Test("Extra probes: half the tiles by default, clamped to the tiles, at most four per tile")
    func extraBudgetIsClamped() throws {
        let grid = try #require(ScreenProbeGrid3D(renderSize: Self.fullHD))
        // data-model.md: budget tiles / 2 = 4,080; capacity 12,240.
        #expect(grid.extraBudget == 4_080)
        #expect(grid.probeCapacity == 12_240)
        #expect(ScreenProbeGrid3D.maximumExtraPerTile == 4)
        #expect(try #require(ScreenProbeGrid3D(renderSize: Self.fullHD, extraBudget: -3)).extraBudget == 0)
        #expect(try #require(ScreenProbeGrid3D(renderSize: Self.fullHD, extraBudget: 100_000)).extraBudget == 8_160)
        #expect(try #require(ScreenProbeGrid3D(renderSize: SizeInt(width: 16, height: 16))).extraBudget == 0)
    }

    @Test("Very large views keep extra probe slots within 16 bits and the light atlas within 16,384 texels")
    func largeViewsStayAddressable() throws {
        // 9600x5400: 600 x 338 = 202,800 tiles, so half of them (101,400) would not fit the 16-bit slots of a tile
        // record, and the probes would pass the 2,048 atlas rows (262,144 probes) a 16,384-texel atlas holds.
        let grid = try #require(ScreenProbeGrid3D(renderSize: SizeInt(width: 9_600, height: 5_400)))
        #expect(grid.extraBudget <= 1 << 16)
        #expect(grid.extraBudget == 262_144 - 202_800)
        #expect(grid.lightAtlasSize.height <= ScreenProbeGrid3D.maximumAtlasSize)
        let eightK = try #require(ScreenProbeGrid3D(renderSize: SizeInt(width: 8_640, height: 4_320)))
        // 540 x 270 = 145,800 tiles: the 16-bit slots, not the atlas, limit the budget (half would be 72,900).
        #expect(eightK.extraBudget == 1 << 16)
    }

    @Test("Probe light atlases hold 128 probes per row of 8x8 texels; harmonics four texels per probe")
    func atlasLayout() throws {
        let grid = try #require(ScreenProbeGrid3D(renderSize: Self.fullHD))
        // 12,240 probes in rows of 128: 96 rows.
        #expect(grid.atlasRows == 96)
        #expect(grid.lightAtlasSize == SizeInt(width: 1_024, height: 768))
        #expect(grid.harmonicsAtlasSize == SizeInt(width: 512, height: 96))
        #expect(grid.atlasOrigin(probe: 0) == PointInt(x: 0, y: 0))
        #expect(grid.atlasOrigin(probe: 129) == PointInt(x: 8, y: 8))
    }

    @Test("Probe memory matches the data model and stays within the milestone budget")
    func probeMemory() throws {
        let grid = try #require(ScreenProbeGrid3D(renderSize: Self.fullHD))
        let mebibyte = 1_048_576.0
        // data-model.md "Probe light": traced radiance 6.0, hit distance 3.0, filtered 6.0, two histories 12.0 and
        // harmonics 0.4 MiB, 27.4 MiB in all.
        let texels = 1_024 * 768
        #expect(grid.lightBytes == texels * (8 + 4 + 8 + 2 * 8) + 512 * 96 * 8)
        #expect(abs(Double(grid.lightBytes) / mebibyte - 27.4) < 0.05)
        // Probe and tile records of this frame and the previous one, and the counters.
        #expect(grid.recordBytes == 2 * (12_240 * 32 + 8_160 * 16) + 16)
        #expect(grid.memoryBytes == grid.lightBytes + grid.recordBytes)
        // SC-304: at most 64 MiB over the 013 commit; the probes alone stay far below it.
        #expect(Double(grid.memoryBytes) / mebibyte < 29)
    }

    @Test("Resources are reused at the same size, rebuilt after a resize and released with their view")
    func resourcesFollowTheirViews() throws {
        var resources = ScreenProbeViews3D<Int>()
        var made = 0
        func make(_: ScreenProbeGrid3D) -> Int {
            made += 1
            return made
        }
        let first = Entity.ID(1)
        let second = Entity.ID(2)
        let preparedA = resources.prepare(view: first, renderSize: Self.fullHD, make: make)
        let preparedB = resources.prepare(view: first, renderSize: Self.fullHD, make: make)
        let a = try #require(preparedA)
        let b = try #require(preparedB)
        #expect(a.resources == b.resources && made == 1)
        #expect(a.isNew && !b.isNew, "A new allocation has no probe history.")
        let preparedResized = resources.prepare(view: first, renderSize: SizeInt(width: 1280, height: 720), make: make)
        let resized = try #require(preparedResized)
        #expect(resized.isNew && made == 2 && resized.grid.tileCount == 80 * 45)
        _ = resources.prepare(view: second, renderSize: Self.fullHD, make: make)
        let emptied = resources.prepare(view: second, renderSize: SizeInt(width: 0, height: 0), make: make)
        #expect(emptied == nil)
        #expect(resources.views.keys.contains(second) == false, "A view that loses its pixels releases its probes.")
        resources.retain([])
        #expect(resources.views.isEmpty)
        #expect(resources.memoryBytes == 0)
    }
}
