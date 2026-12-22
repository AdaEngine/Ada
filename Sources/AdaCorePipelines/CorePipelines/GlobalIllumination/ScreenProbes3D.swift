import AdaECS
import AdaUtils
import Math

/// The GPU counters of a view's screen probes in its last completed frame, downloaded on request.
public struct ScreenProbeCounters: Sendable, Equatable, Codable {
    /// Regular and extra probes that were placed on a surface.
    public var validProbes: Int
    /// Extra probes claimed where a tile's regular probes lie on other surfaces.
    public var extraProbes: Int
    /// Probes whose history no previous probe could give.
    public var rejectedHistory: Int

    /// `rejectedHistory / validProbes`, 0 without probes.
    public var rejectedHistoryShare: Double {
        validProbes > 0 ? Double(rejectedHistory) / Double(validProbes) : 0
    }

    public init(validProbes: Int = 0, extraProbes: Int = 0, rejectedHistory: Int = 0) {
        self.validProbes = validProbes
        self.extraProbes = extraProbes
        self.rejectedHistory = rejectedHistory
    }
}

/// The screen probes of one view (specification 014, data-model.md "Probe grid" and "Probe light").
///
/// One regular probe stands for each tile of 16x16 render pixels; extra probes, claimed on the GPU where a tile's
/// depth breaks, follow the regular ones up to a budget. Each probe stores 8x8 directions of light in atlases of 128
/// probes per row, and four texels of spherical harmonics.
struct ScreenProbeGrid3D: Equatable, Sendable {
    /// Render pixels per tile side.
    static let tileSize = 16
    /// The most extra probes one tile may hold.
    static let maximumExtraPerTile = 4
    /// Directions per probe side: 8x8 octahedral texels.
    static let directionResolution = 8
    /// Probes per row of the atlases.
    static let probesPerAtlasRow = 128
    /// Texels per probe in the spherical harmonics atlas: red, green, blue and the sky.
    static let harmonicsTexelsPerProbe = 4
    /// The largest light atlas side that every supported device can make.
    static let maximumAtlasSize = 16_384
    /// Bytes of a probe record and a tile record in their storage buffers.
    static let probeRecordBytes = 32
    static let tileRecordBytes = 16
    /// Bytes of the counters of a view: extra probes claimed, probes whose history was rejected.
    static let counterBytes = 16

    let renderSize: SizeInt
    /// Tile columns and rows.
    let tiles: SizeInt
    /// Extra probes the view may place in a frame.
    let extraBudget: Int

    var tileCount: Int { tiles.width * tiles.height }
    /// Regular and extra probes together.
    var probeCapacity: Int { tileCount + extraBudget }
    var atlasRows: Int { (probeCapacity + Self.probesPerAtlasRow - 1) / Self.probesPerAtlasRow }

    /// The size of the radiance, hit distance, filtered and history atlases.
    var lightAtlasSize: SizeInt {
        SizeInt(width: Self.probesPerAtlasRow * Self.directionResolution, height: atlasRows * Self.directionResolution)
    }

    var harmonicsAtlasSize: SizeInt {
        SizeInt(width: Self.probesPerAtlasRow * Self.harmonicsTexelsPerProbe, height: atlasRows)
    }

    /// GPU bytes of the probe light: traced radiance (`rgba16f`), hit distance (`r32f`), the filtered radiance and two
    /// histories (`rgba16f`), and the spherical harmonics (`rgba16f`).
    var lightBytes: Int {
        let atlas = lightAtlasSize.width * lightAtlasSize.height
        let harmonics = harmonicsAtlasSize.width * harmonicsAtlasSize.height
        return atlas * (8 + 4 + 8 + 2 * 8) + harmonics * 8
    }

    /// GPU bytes of the probe and tile records of this frame and the previous one, and of the counters.
    var recordBytes: Int {
        2 * (probeCapacity * Self.probeRecordBytes + tileCount * Self.tileRecordBytes) + Self.counterBytes
    }

    var memoryBytes: Int { lightBytes + recordBytes }

    /// Extra probes a tile record can address: their slots are packed in 16 bits.
    static let maximumExtraBudget = 1 << 16

    /// Nil for a view without pixels. The extra budget defaults to half the tiles and is clamped to `[0, tiles]`, to
    /// the 16-bit slots of a tile record, and to the probes a light atlas of ``maximumAtlasSize`` texels holds.
    init?(renderSize: SizeInt, extraBudget: Int? = nil) {
        guard renderSize.width > 0, renderSize.height > 0 else {
            return nil
        }
        self.renderSize = renderSize
        tiles = SizeInt(
            width: (renderSize.width + Self.tileSize - 1) / Self.tileSize,
            height: (renderSize.height + Self.tileSize - 1) / Self.tileSize
        )
        let count = tiles.width * tiles.height
        let atlasProbes = (Self.maximumAtlasSize / Self.directionResolution) * Self.probesPerAtlasRow
        let limit = min(count, Self.maximumExtraBudget, max(atlasProbes - count, 0))
        self.extraBudget = min(max(extraBudget ?? count / 2, 0), limit)
    }

    /// The first texel of a probe in the light atlases.
    func atlasOrigin(probe: Int) -> PointInt {
        PointInt(
            x: (probe % Self.probesPerAtlasRow) * Self.directionResolution,
            y: (probe / Self.probesPerAtlasRow) * Self.directionResolution
        )
    }
}

/// The probe resources of each view, made when a view first needs them or changes size, and released with it.
struct ScreenProbeViews3D<Resources> {
    struct Prepared {
        let grid: ScreenProbeGrid3D
        let resources: Resources
        /// True when the resources were just made: they hold no history.
        let isNew: Bool
    }

    private(set) var views: [Entity.ID: (grid: ScreenProbeGrid3D, resources: Resources)] = [:]

    /// GPU bytes of every view's probes.
    var memoryBytes: Int {
        views.values.reduce(0) { $0 + $1.grid.memoryBytes }
    }

    /// The view's resources for its render size; nil, and released, for a view without pixels.
    mutating func prepare(view: Entity.ID, renderSize: SizeInt, make: (ScreenProbeGrid3D) -> Resources) -> Prepared? {
        guard let grid = ScreenProbeGrid3D(renderSize: renderSize) else {
            views.removeValue(forKey: view)
            return nil
        }
        if let existing = views[view], existing.grid == grid {
            return Prepared(grid: grid, resources: existing.resources, isNew: false)
        }
        let resources = make(grid)
        views[view] = (grid, resources)
        return Prepared(grid: grid, resources: resources, isNew: true)
    }

    mutating func remove(view: Entity.ID) {
        views.removeValue(forKey: view)
    }

    mutating func retain(_ active: Set<Entity.ID>) {
        views = views.filter { active.contains($0.key) }
    }
}

extension ScreenProbeViews3D: Sendable where Resources: Sendable {}
