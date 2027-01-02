import AdaECS
import AdaRender
import AdaUtils
import Math
import Synchronization

/// Cluster rendering is opt-in; old scenes retain their existing draw path.
public enum MeshletVisibilityMode3D: String, Codable, Sendable, CaseIterable {
    case disabled
    case cpuReference
    case gpu
}

/// Per-camera performance/debug controls. Camera culling never controls the shadow caster list.
public struct MeshVisibilitySettings3D: Codable, Sendable {
    public var frustumCulling: Bool
    public var lod: Bool
    public var distanceCulling: Bool
    /// Opt-in current-frame GPU Hi-Z/indirect rendering; unsupported devices keep CPU visibility.
    public var gpuOcclusion: Bool = false
    public var meshlets: MeshletVisibilityMode3D = .disabled
    /// Maximum conservative hierarchy error in output pixels; zero preserves the original meshlet partition.
    public var meshletLODPixelError: Float = 0

    public init(frustumCulling: Bool = true, lod: Bool = true, distanceCulling: Bool = true) {
        self.init(frustumCulling: frustumCulling, lod: lod, distanceCulling: distanceCulling, gpuOcclusion: false)
    }

    public init(frustumCulling: Bool = true, lod: Bool = true, distanceCulling: Bool = true, gpuOcclusion: Bool) {
        self.frustumCulling = frustumCulling
        self.lod = lod
        self.distanceCulling = distanceCulling
        self.gpuOcclusion = gpuOcclusion
    }
    private enum CodingKeys: String, CodingKey { case frustumCulling, lod, distanceCulling, gpuOcclusion, meshlets, meshletLODPixelError }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        frustumCulling = try values.decodeIfPresent(Bool.self, forKey: .frustumCulling) ?? true
        lod = try values.decodeIfPresent(Bool.self, forKey: .lod) ?? true
        distanceCulling = try values.decodeIfPresent(Bool.self, forKey: .distanceCulling) ?? true
        gpuOcclusion = try values.decodeIfPresent(Bool.self, forKey: .gpuOcclusion) ?? false
        meshlets = try values.decodeIfPresent(MeshletVisibilityMode3D.self, forKey: .meshlets) ?? .disabled
        meshletLODPixelError = try values.decodeIfPresent(Float.self, forKey: .meshletLODPixelError) ?? 0
    }
}

/// One extracted mesh entity, before camera/cascade visibility and static LOD selection.
public struct Mesh3DRenderSource: Sendable {
    /// Nil draws the ordinary source once; a nonnil array supplies static local placements.
    public var instances: [Mesh3DInstance]? { didSet { instanceRevision = RID() } }
    /// Stable across camera-only frames; editing placements invalidates cached membership.
    public private(set) var instanceRevision = RID()
    public var previousInstances: [Mesh3DInstance]?
    public var drawPass: any DrawPass
    public var entity: Entity.ID
    public var mesh: Mesh
    public var materials: [Material]
    public var transform: Transform3D
    public var previousTransform: Transform3D
    public var bounds: AABB?
    public var alternatives: [Mesh]
    public var thresholds: [Float]
    public var hysteresis: Float
    public var maximumDistance: Float?
    /// Optional camera-to-hit distance for hardware path tracing, independent of raster culling.
    public var pathTracingMaximumDistance: Float?
    public var fadeDistance: Float
    public var forceVisible: Bool
    public var castShadows: Bool
    public var receiveShadows: Bool
    /// The resolved ``PathTracingGeometry3D`` of the mesh entity or its nearest ancestor.
    public var pathTracing: PathTracingGeometry3D?
    /// False for terrain and for entities opted out through ``GlobalIlluminationOccluder3D``.
    package var occludes = true
    /// False for entities opted out through ``GlobalIlluminationOccluder3D/contributesLight``.
    package var contributesLight = true
    public var skinningBuffer: (any UniformBuffer)?
    /// First joint of this instance inside a packed GPU palette.
    public var skinningOffset: Int
    /// Morph history buffers by part (see ``morphKey(model:part:)``); empty when no part moved away from its rest shape.
    public var morphBuffers: [UInt64: any UniformBuffer]
    /// Remains true at zero weights, so a supported path cannot change just because a morph starts.
    package var hasMorphWeights = false
    package var decals: [Decal3DPartKey: Decal3DDraw] = [:]

    /// The key of a mesh part in ``morphBuffers``.
    public static func morphKey(model: Int, part: Int) -> UInt64 {
        UInt64(truncatingIfNeeded: model) << 32 | UInt64(truncatingIfNeeded: part)
    }

    public init(
        entity: Entity.ID,
        drawPass: any DrawPass,
        mesh: Mesh,
        materials: [Material],
        transform: Transform3D,
        bounds: AABB?,
        alternatives: [Mesh] = [],
        thresholds: [Float] = [],
        hysteresis: Float = 0.15,
        maximumDistance: Float? = nil,
        fadeDistance: Float = 4,
        forceVisible: Bool = false,
        castShadows: Bool = true,
        receiveShadows: Bool = true,
        skinningBuffer: (any UniformBuffer)? = nil,
        previousTransform: Transform3D? = nil,
        morphBuffers: [UInt64: any UniformBuffer] = [:],
        skinningOffset: Int = 0
    ) {
        self.morphBuffers = morphBuffers
        self.previousTransform = previousTransform ?? transform
        self.drawPass = drawPass
        self.entity = entity
        self.mesh = mesh
        self.materials = materials
        self.transform = transform
        self.bounds = bounds
        self.alternatives = alternatives
        self.thresholds = thresholds
        self.hysteresis = hysteresis
        self.maximumDistance = maximumDistance
        self.fadeDistance = fadeDistance
        self.forceVisible = forceVisible
        self.castShadows = castShadows
        self.receiveShadows = receiveShadows
        self.skinningBuffer = skinningBuffer
        self.skinningOffset = skinningOffset
    }
}

public struct ExtractedMesh3DSources: Resource {
    /// Meshes drawn by raster passes, including ``PathTracingGeometry3D/rasterOnly`` ones.
    public var meshes: [Mesh3DRenderSource] = [] {
        didSet {
            transformChanges = nil
            batchRevision = nil
        }
    }
    /// ``PathTracingGeometry3D/pathTracingOnly`` proxies, intersected by the path tracer only.
    public var pathTracingProxies: [Mesh3DRenderSource] = []
    /// Stable indices changed since the preceding extraction. Nil requires consumers
    /// to reconcile the whole source list, including its membership and material state.
    package var transformChanges: [Int]?
    /// Consecutive snapshots share a token while geometry, materials and motion state stay fixed.
    /// Explicit placements share it only while stationary. With a nonempty change list,
    /// a token identifies rigid meshes whose matrices can be refreshed per source.
    package var batchRevision: RID?
    public init() {}

    /// The meshes the path tracer intersects: raster meshes that are not raster-only, plus the proxies.
    public var pathTracedMeshes: [Mesh3DRenderSource] {
        guard meshes.contains(where: { $0.pathTracing == PathTracingGeometry3D.rasterOnly }) || !pathTracingProxies.isEmpty else {
            return meshes
        }
        return meshes.filter { $0.pathTracing != PathTracingGeometry3D.rasterOnly } + pathTracingProxies
    }
}

public struct Visibility3DCount: Codable, Sendable {
    public var candidates = 0
    public var visibleMeshes = 0
    public var frustumRejected = 0
    public var distanceRejected = 0
    public var drawCalls = 0
    public var triangles = 0
    public var lod0Triangles = 0
    public var lodInstances: [Int] = [0, 0, 0]
    public init() {}

    mutating func merge(_ other: Self) {
        candidates += other.candidates
        visibleMeshes += other.visibleMeshes
        frustumRejected += other.frustumRejected
        distanceRejected += other.distanceRejected
        drawCalls += other.drawCalls
        triangles += other.triangles
        lod0Triangles += other.lod0Triangles
        for level in lodInstances.indices { lodInstances[level] += other.lodInstances[level] }
    }
}

/// Local debug counters, independent of GPU timing collection.
public final class Render3DVisibilityStatistics: Resource, Sendable {
    private let state = Mutex<[String: Visibility3DCount]>([:])
    public init() {}
    public func record(_ count: Visibility3DCount, view: Entity.ID, pass: Int) {
        state.withLock { $0["\(view):\(pass < 0 ? "camera" : "shadow\(pass)")"] = count }
    }

    public var snapshots: [String: Visibility3DCount] { state.withLock { $0 } }
}

/// Metal/D3D clip convention: -W<=X,Y<=W, 0<=Z<=W. Conservative world-AABB rejection.
public enum MeshVisibility3DMath {
    public static func intersects(_ bounds: AABB, viewProjection: Transform3D) -> Bool {
        MeshVisibilityFrustum3D(viewProjection: viewProjection).intersects(bounds)
    }

    public static func transformed(_ bounds: AABB, by matrix: Transform3D) -> AABB {
        let center = (matrix * Vector4(bounds.center, 1)).xyz
        let e = bounds.halfExtents
        let extents = Vector3(
            abs(matrix.x.x) * e.x + abs(matrix.y.x) * e.y + abs(matrix.z.x) * e.z,
            abs(matrix.x.y) * e.x + abs(matrix.y.y) * e.y + abs(matrix.z.y) * e.z,
            abs(matrix.x.z) * e.x + abs(matrix.y.z) * e.y + abs(matrix.z.z) * e.z
        )
        return AABB(center: center, halfExtents: extents)
    }

    public static func projectedDiameter(_ bounds: AABB, view: Transform3D, projection: Transform3D) -> Float {
        let radius = bounds.halfExtents.length
        let position = (view * Vector4(bounds.center, 1)).xyz
        let scale = abs(projection.y.y)
        if abs(projection.z.w) < 0.5 {
            return radius * scale
        }
        let depth = max(abs(position.z) - radius, 0.01)
        return radius * scale / depth
    }

    public static func selectLOD(size: Float, thresholds: [Float], levels: Int, previous: Int?, hysteresis: Float) -> Int {
        guard levels > 1, thresholds.count >= levels - 1,
            thresholds.prefix(levels - 1).allSatisfy({ $0.isFinite && $0 > 0 })
        else {
            return 0
        }
        for index in 1..<(levels - 1) where thresholds[index] >= thresholds[index - 1] {
            return 0
        }
        var level = min(max(previous ?? 0, 0), levels - 1)
        let margin = finiteRenderValue(hysteresis, fallback: 0.15, range: 0...0.4)
        while level < levels - 1 && size < thresholds[level] * (1 - (previous == nil ? 0 : margin)) { level += 1 }
        while level > 0 && size > thresholds[level - 1] * (1 + (previous == nil ? 0 : margin)) { level -= 1 }
        return level
    }
}

/// Prepares the six planes once per view/pass instead of allocating them for every mesh.
public struct MeshVisibilityFrustum3D: Sendable {
    private let planes: [Vector4]

    public init(viewProjection: Transform3D) {
        let row0 = viewProjection.row(at: 0)
        let row1 = viewProjection.row(at: 1)
        let row2 = viewProjection.row(at: 2)
        let row3 = viewProjection.row(at: 3)
        planes = [row3 + row0, row3 - row0, row3 + row1, row3 - row1, row2, row3 - row2]
    }

    public func intersects(_ bounds: AABB) -> Bool {
        if !bounds.center.x.isFinite || !bounds.center.y.isFinite || !bounds.center.z.isFinite {
            return true
        }
        for plane in planes {
            let radius = abs(plane.x) * bounds.halfExtents.x + abs(plane.y) * bounds.halfExtents.y + abs(plane.z) * bounds.halfExtents.z
            if plane.xyz.dot(bounds.center) + plane.w + radius < -0.0001 {
                return false
            }
        }
        return true
    }

    /// A fully contained part needs no cluster classification or index copy; draw its original geometry.
    public func fullyContains(_ bounds: AABB) -> Bool {
        for plane in planes {
            let radius = abs(plane.x) * bounds.halfExtents.x + abs(plane.y) * bounds.halfExtents.y + abs(plane.z) * bounds.halfExtents.z
            let distance = plane.xyz.dot(bounds.center) + plane.w
            if !distance.isFinite || !radius.isFinite || distance - radius < 0.0001 {
                return false
            }
        }
        return true
    }
}
