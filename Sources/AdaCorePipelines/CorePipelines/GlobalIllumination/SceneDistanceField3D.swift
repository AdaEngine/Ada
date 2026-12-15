import AdaECS
import AdaUtils
import Math
import Synchronization

/// The camera-following distance field of one view: which bricks must be refreshed and from which instances.
///
/// Each level is a wrapping window of bricks around the camera. A brick keeps its storage place while the
/// camera moves, so only bricks that enter the window or whose surroundings changed are written again.
struct SceneDistanceField3D: Sendable {
    static let levelCount = 4
    static let resolution = 128
    static let brickResolution = 8
    static let bricksPerAxis = resolution / brickResolution
    static let finestVoxelSize: Float = 0.1
    static let maximumBrickUpdates = 512
    static let maximumInstances = 16_384
    /// How far from an instance a stored distance still depends on it, in voxels of the level.
    static let influenceVoxels: Float = 4
    /// Placements farther than this from every view are not collected: half of the coarsest range with a quarter
    /// of margin, so that scenery at the edge does not flicker in and out, plus the reach of a stored distance.
    static let placementRadius: Float = Float(resolution) * voxelSize(level: levelCount - 1) / 2 * 1.25 + voxelSize(level: levelCount - 1) * influenceVoxels

    private static let bricksPerLevel = bricksPerAxis * bricksPerAxis * bricksPerAxis

    struct BrickUpdate: Sendable {
        let level: Int
        /// The brick position in world space, in bricks of its level.
        let coordinate: SIMD3<Int>
        /// The brick position inside the wrapping volume texture, in bricks.
        let storage: SIMD3<Int>
        /// Indices into ``SceneDistanceField3D/Update/instances``.
        var instances: [Int]
    }

    struct Update: Sendable {
        var instances: [SceneDistanceFieldInstance3D] = []
        var bricks: [BrickUpdate] = []
        var droppedInstances = 0
        var pendingBricks = 0
        /// The lowest voxel covered by each level, in voxels of that level.
        var firstVoxels: [SIMD3<Int>] = []
    }

    private struct Level: Sendable {
        /// The lowest brick of the window; nil before the first update.
        var origin: SIMD3<Int>?
        /// Storage indices whose content is out of date.
        var dirty: Set<Int> = []
    }

    private let instanceLimit: Int
    private var levels = Array(repeating: Level(), count: levelCount)
    private var known: [OccluderPlacement3D.ID: SceneDistanceFieldInstance3D] = [:]

    init(maximumInstances: Int = maximumInstances) {
        self.instanceLimit = maximumInstances
    }

    static func voxelSize(level: Int) -> Float {
        finestVoxelSize * Float(1 << level)
    }

    static func brickSize(level: Int) -> Float {
        voxelSize(level: level) * Float(brickResolution)
    }

    mutating func update(camera: Vector3, instances: [SceneDistanceFieldInstance3D]) -> Update {
        var update = Update()
        update.instances = closest(instances, to: camera)
        update.droppedInstances = instances.count - update.instances.count
        scroll(to: camera)
        invalidate(changesIn: update.instances)
        update.bricks = takeBricks(nearest: camera)
        assign(update.instances, to: &update.bricks)
        update.pendingBricks = levels.reduce(0) { $0 + $1.dirty.count }
        update.firstVoxels = levels.map { ($0.origin ?? .zero) &* SIMD3(repeating: Self.brickResolution) }
        return update
    }

    /// Keeps the nearest instances within the limit, in their original order.
    private func closest(_ instances: [SceneDistanceFieldInstance3D], to camera: Vector3) -> [SceneDistanceFieldInstance3D] {
        guard instances.count > instanceLimit else {
            return instances
        }
        let distances = instances.map { instance in
            (camera - min(max(camera, instance.bounds.min), instance.bounds.max)).squaredLength
        }
        let kept = instances.indices.sorted { (distances[$0], $0) < (distances[$1], $1) }.prefix(instanceLimit)
        return kept.sorted().map { instances[$0] }
    }

    private mutating func scroll(to camera: Vector3) {
        for index in levels.indices {
            let size = Self.brickSize(level: index)
            let center = SIMD3(Self.brick(camera.x, size), Self.brick(camera.y, size), Self.brick(camera.z, size))
            let origin = center &- SIMD3(repeating: Self.bricksPerAxis / 2)
            guard let previous = levels[index].origin else {
                levels[index].origin = origin
                levels[index].dirty = Set(0..<Self.bricksPerLevel)
                continue
            }
            guard previous != origin else {
                continue
            }
            levels[index].origin = origin
            for storage in 0..<Self.bricksPerLevel
            where Self.coordinate(storage: storage, origin: previous) != Self.coordinate(storage: storage, origin: origin) {
                levels[index].dirty.insert(storage)
            }
        }
    }

    private mutating func invalidate(changesIn instances: [SceneDistanceFieldInstance3D]) {
        var current: [OccluderPlacement3D.ID: SceneDistanceFieldInstance3D] = [:]
        current.reserveCapacity(instances.count)
        var changed: [AABB] = []
        for instance in instances {
            current[instance.id] = instance
            // The place of a field or of the surface data inside the shared data does not change what a brick stores;
            // whether the instance blocks or lights does, and so do new surface colours.
            if let previous = known[instance.id], previous.transform == instance.transform, previous.field.key == instance.field.key,
               previous.occludes == instance.occludes, previous.contributesLight == instance.contributesLight,
               previous.surface?.key == instance.surface?.key {
                continue
            }
            changed.append(instance.bounds)
            if let previous = known[instance.id] {
                changed.append(previous.bounds)
            }
        }
        for (id, previous) in known where current[id] == nil {
            changed.append(previous.bounds)
        }
        known = current
        for bounds in changed {
            for level in levels.indices {
                guard let (from, to) = brickRange(touching: bounds, level: level) else { continue }
                Self.forEachBrick(from: from, to: to) { storage in
                    levels[level].dirty.insert(storage)
                }
            }
        }
    }

    /// Removes and returns the most urgent bricks: nearest in bricks of their own level, then the finer level.
    private mutating func takeBricks(nearest camera: Vector3) -> [BrickUpdate] {
        var candidates: [(distance: Float, level: Int, storage: Int)] = []
        for (index, level) in levels.enumerated() {
            guard let origin = level.origin else {
                continue
            }
            let position = camera / Self.brickSize(level: index)
            for storage in level.dirty {
                let coordinate = Self.coordinate(storage: storage, origin: origin)
                let center = Vector3(Float(coordinate.x), Float(coordinate.y), Float(coordinate.z)) + Vector3(0.5, 0.5, 0.5)
                candidates.append(((center - position).squaredLength, index, storage))
            }
        }
        candidates.sort { ($0.distance, $0.level, $0.storage) < ($1.distance, $1.level, $1.storage) }
        return candidates.prefix(Self.maximumBrickUpdates).compactMap { candidate in
            levels[candidate.level].dirty.remove(candidate.storage)
            guard let origin = levels[candidate.level].origin else {
                return nil
            }
            let coordinate = Self.coordinate(storage: candidate.storage, origin: origin)
            return BrickUpdate(
                level: candidate.level,
                coordinate: coordinate,
                storage: Self.storagePosition(candidate.storage),
                instances: []
            )
        }
    }

    private func assign(_ instances: [SceneDistanceFieldInstance3D], to bricks: inout [BrickUpdate]) {
        guard !bricks.isEmpty else {
            return
        }
        // Most frames only recompose a few bricks. Large meshes (walls and floors) can
        // overlap a whole level. Visit the smaller of the affected volume and the selection.
        var selected = Array(repeating: [Int](), count: Self.levelCount)
        var lookup = Array(repeating: -1, count: Self.levelCount * Self.bricksPerLevel)
        for (index, brick) in bricks.enumerated() {
            selected[brick.level].append(index)
            lookup[brick.level * Self.bricksPerLevel + Self.storageIndex(brick.coordinate)] = index
        }
        for (instanceIndex, instance) in instances.enumerated() {
            for level in selected.indices where !selected[level].isEmpty {
                guard let (from, to) = brickRange(touching: instance.bounds, level: level) else { continue }
                let span = (to &- from) &+ SIMD3(repeating: 1)
                if span.x * span.y * span.z <= selected[level].count {
                    Self.forEachBrick(from: from, to: to) { storage in
                        let index = lookup[level * Self.bricksPerLevel + storage]
                        if index >= 0 { bricks[index].instances.append(instanceIndex) }
                    }
                } else {
                    for index in selected[level] {
                        let p = bricks[index].coordinate
                        if p.x >= from.x, p.x <= to.x, p.y >= from.y, p.y <= to.y, p.z >= from.z, p.z <= to.z {
                            bricks[index].instances.append(instanceIndex)
                        }
                    }
                }
            }
        }
    }

    /// The inclusive window bounds influenced by a placement, shared by invalidation and assignment.
    private func brickRange(touching bounds: AABB, level: Int) -> (SIMD3<Int>, SIMD3<Int>)? {
        guard let origin = levels[level].origin else {
            return nil
        }
        let size = Self.brickSize(level: level)
        let reach = Self.voxelSize(level: level) * Self.influenceVoxels
        let low = bounds.min - Vector3(reach, reach, reach)
        let high = bounds.max + Vector3(reach, reach, reach)
        let last = origin &+ SIMD3(repeating: Self.bricksPerAxis - 1)
        let first = SIMD3(Self.brick(low.x, size), Self.brick(low.y, size), Self.brick(low.z, size))
        let end = SIMD3(Self.brick(high.x, size), Self.brick(high.y, size), Self.brick(high.z, size))
        let from = SIMD3(max(first.x, origin.x), max(first.y, origin.y), max(first.z, origin.z))
        let to = SIMD3(min(end.x, last.x), min(end.y, last.y), min(end.z, last.z))
        guard from.x <= to.x, from.y <= to.y, from.z <= to.z else {
            return nil
        }
        return (from, to)
    }

    private static func forEachBrick(from: SIMD3<Int>, to: SIMD3<Int>, _ body: (Int) -> Void) {
        for z in from.z...to.z {
            for y in from.y...to.y {
                for x in from.x...to.x {
                    body(Self.storageIndex(SIMD3(x, y, z)))
                }
            }
        }
    }

    /// The brick containing a position, clamped so that extreme or invalid positions stay representable.
    private static func brick(_ position: Float, _ size: Float) -> Int {
        let value = (position / size).rounded(.down)
        guard value.isFinite else {
            return 0
        }
        return Int(min(max(value, -1_000_000_000), 1_000_000_000))
    }

    private static func wrap(_ value: Int) -> Int {
        let remainder = value % bricksPerAxis
        return remainder < 0 ? remainder + bricksPerAxis : remainder
    }

    private static func storageIndex(_ coordinate: SIMD3<Int>) -> Int {
        wrap(coordinate.x) + bricksPerAxis * (wrap(coordinate.y) + bricksPerAxis * wrap(coordinate.z))
    }

    private static func storagePosition(_ index: Int) -> SIMD3<Int> {
        SIMD3(index % bricksPerAxis, index / bricksPerAxis % bricksPerAxis, index / (bricksPerAxis * bricksPerAxis))
    }

    private static func coordinate(storage index: Int, origin: SIMD3<Int>) -> SIMD3<Int> {
        let storage = storagePosition(index)
        return SIMD3(
            origin.x + wrap(storage.x - origin.x),
            origin.y + wrap(storage.y - origin.y),
            origin.z + wrap(storage.z - origin.z)
        )
    }
}

/// The fields of the views that run dynamic global illumination.
final class SceneDistanceField3DViews: Resource, Sendable {
    struct Update: Sendable {
        var field = SceneDistanceField3D.Update()
        /// The view is new or changed size, so its screen resources must be created again.
        var reallocatesScreenResources = false
    }

    private struct View: Sendable {
        var field = SceneDistanceField3D()
        var screenSize: SizeInt?
    }

    private let views = Mutex<[Entity.ID: View]>([:])

    var activeViews: Set<Entity.ID> {
        views.withLock { Set($0.keys) }
    }

    func update(view: Entity.ID, camera: Vector3, instances: [SceneDistanceFieldInstance3D], screenSize: SizeInt) -> Update {
        views.withLock { views in
            let resized = views[view]?.screenSize != screenSize
            views[view, default: View()].screenSize = screenSize
            let field = views[view, default: View()].field.update(camera: camera, instances: instances)
            return Update(field: field, reallocatesScreenResources: resized)
        }
    }

    /// Releases every view that is not listed: removed views and views where the method stopped being active.
    func retain(_ active: Set<Entity.ID>) {
        views.withLock { views in
            views = views.filter { active.contains($0.key) }
        }
    }
}
