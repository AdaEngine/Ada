import AdaApp
import AdaECS
import AdaRender
import Synchronization

/// The dynamic global illumination method a camera asks for.
///
/// Choose `.dynamic` to request SOLYARA. Its surface cache propagates diffuse light
/// between surfaces over successive updates. Screen probes gather that light for the camera.
public enum GlobalIlluminationMethod3D: String, Codable, Sendable, CaseIterable {
    case projectDefault, off, dynamic

    /// A value written by a newer engine falls back to the project default.
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .projectDefault
    }
}

/// Developer visualization of the dynamic lighting scene representation.
public enum GlobalIlluminationDebugView3D: String, Codable, Sendable, CaseIterable {
    /// ``surfaceColor`` shows the colour that the surface cache holds, ``surfaceLight`` the light stored in it,
    /// and ``indirectLight`` the bounced light that reaches the image. ``screenProbes`` marks the screen probes on the
    /// image, regular probes as squares and extra probes as diamonds, each filled with the light it gathered.
    case none, distanceField, skyVisibility, surfaceColor, surfaceLight, indirectLight, screenProbes

    /// A value written by a newer engine falls back to normal rendering.
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? Self.none
    }
}

/// The method used by cameras that keep ``GlobalIlluminationMethod3D/projectDefault``.
public struct GlobalIlluminationProjectDefault3D: Resource, Sendable {
    public var method: GlobalIlluminationMethod3D

    public init(method: GlobalIlluminationMethod3D = .off) {
        self.method = method
    }
}

/// Opts an entity and its descendants out of dynamic lighting occlusion, out of lighting their neighbours, or both.
@Component
public struct GlobalIlluminationOccluder3D: Codable, Sendable {
    /// False lets light through the geometry: it blocks neither the sun, the other directional lights, the sky nor the
    /// light that the surface cache gathers.
    public var isOccluder: Bool
    /// False keeps the geometry out of the surface cache, so it does not light its neighbours. True with
    /// ``isOccluder`` false lets the geometry light its neighbours without blocking any light.
    ///
    /// Until it is set, in the initializer, in a saved scene or by assignment, it follows ``isOccluder``: geometry that
    /// stops blocking light also stops lighting its neighbours unless it is asked to.
    public var contributesLight: Bool {
        get { chosenContribution ?? isOccluder }
        set { chosenContribution = newValue }
    }

    /// Nil until ``contributesLight`` is set.
    private var chosenContribution: Bool?

    /// - Parameters:
    ///   - isOccluder: Whether the geometry blocks light.
    ///   - contributesLight: Whether the geometry lights its neighbours; nil follows `isOccluder`, so that geometry that
    ///     blocks no light also lights nothing unless it is asked to.
    public init(isOccluder: Bool = true, contributesLight: Bool? = nil) {
        self.isOccluder = isOccluder
        self.chosenContribution = contributesLight
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isOccluder = try container.decodeIfPresent(Bool.self, forKey: .isOccluder) ?? true
        self.chosenContribution = try container.decodeIfPresent(Bool.self, forKey: .contributesLight)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isOccluder, forKey: .isOccluder)
        try container.encodeIfPresent(chosenContribution, forKey: .contributesLight)
    }

    private enum CodingKeys: CodingKey {
        case isOccluder
        case contributesLight
    }
}

/// What dynamic global illumination did for each camera in the last frame.
public final class Render3DGlobalIlluminationStatistics: Resource, Sendable {
    public struct Snapshot: Codable, Sendable, Equatable {
        /// The camera's own choice.
        public var requested = GlobalIlluminationMethod3D.projectDefault
        /// ``GlobalIlluminationMethod3D/off`` or ``GlobalIlluminationMethod3D/dynamic``.
        public var active = GlobalIlluminationMethod3D.off
        /// Why dynamic lighting was requested but is not running.
        public var fallbackReason: String?
        public var representedMeshes = 0
        public var pendingMeshes = 0
        public var excludedMeshes = 0
        /// Meshes that block light but neither reflect nor emit it, because their surface data failed to build or
        /// exceeded its budget.
        public var surfacelessMeshes = 0
        /// Placements over the instance budget; the farthest are dropped first.
        public var droppedInstances = 0
        /// GPU memory held for the view, including the shared mesh data.
        public var memoryBytes = 0
        /// Volume bricks written in the last frame.
        public var updatedBricks = 0
        /// Voxels of the cache bricks refreshed in the last frame, 512 per brick.
        public var cachedVoxels = 0
        /// Lights that lit the surface cache, and lights that were left out of it.
        public var contributingLights = 0
        public var leftOutLights = 0
        /// Why lights were left out of the cache.
        public var leftOutReasons: [String] = []
        /// SOLYARA reports up to eight refreshes of the nearest occupied cache brick.
        /// Light continues to propagate after the counter reaches eight.
        public var bounces = 0
        /// Indirect methods that the cache replaced on this camera, such as screen-space GI and dynamic probes.
        public var suppressed: [String] = []
        /// Cache volumes in bytes.
        public var cacheMemoryBytes = 0
        /// Directional lights that received visibility from the scene field.
        public var sunShadowed = 0
        /// Tiles of the view: the most regular screen probes it can place.
        public var regularProbes = 0
        /// Extra screen probes the view may place in a frame where a tile's depth breaks.
        public var extraProbeBudget = 0
        /// GPU bytes of the view's screen probes, included in ``memoryBytes``.
        public var probeMemoryBytes = 0
    }

    /// Whether dynamic lighting ran for the view in the last frame, so that it replaces the other indirect methods.
    ///
    /// The cache already carries the light that screen-space GI and relit probes would add; both together would count it twice.
    func replacesOtherIndirectLight(view: Entity.ID) -> Bool {
        state.withLock { $0["\(view)"].map { $0.active == .dynamic && $0.fallbackReason == nil } ?? false }
    }

    private let state = Mutex<[String: Snapshot]>([:])
    private let probes = Mutex<[Entity.ID: ScreenProbeSet3D]>([:])

    public init() {}

    /// Snapshots keyed by the camera's entity identifier.
    public var snapshots: [String: Snapshot] {
        state.withLock { $0 }
    }

    /// Downloads the screen probe counters of the view's last completed frame: probes placed, extra probes, and
    /// probes that started again without history. Nil when the view does not run dynamic global illumination.
    ///
    /// The render loop never reads them back on its own; each call waits for one small GPU download.
    public func screenProbeCounters(for view: Entity.ID) async throws -> ScreenProbeCounters? {
        guard let set = probes.withLock({ $0[view] }) else {
            return nil
        }
        return try await set.counters()
    }

    func record(_ snapshot: Snapshot, view: Entity.ID) {
        record(snapshot, view: view, probes: nil)
    }

    func record(_ snapshot: Snapshot, view: Entity.ID, probes set: ScreenProbeSet3D?) {
        state.withLock { $0["\(view)"] = snapshot }
        probes.withLock { $0[view] = set }
    }

    func retain(_ views: Set<Entity.ID>) {
        let keys = Set(views.map { "\($0)" })
        state.withLock { state in
            state = state.filter { keys.contains($0.key) }
        }
        probes.withLock { probes in
            probes = probes.filter { views.contains($0.key) }
        }
    }
}

/// What a view that asks for dynamic global illumination has to work with.
struct GlobalIlluminationConditions3D: Equatable {
    var usesPathTracing = false
    var isSupportedPlatform = isPlatformSupported
    var supportsComputePasses = true
    var filtersFloatTextures = true
    var usesRasterizationRateMap = false
    /// What the device reported when one of the compute passes could not be created.
    var pipelineFailure: String?

    /// Windows and Linux with Vulkan and macOS with Metal come first; other platforms keep ordinary lighting.
    static var isPlatformSupported: Bool {
        #if SAGA_WEBGPU
        false
        #elseif os(macOS) || os(Windows) || os(Linux)
        true
        #else
        false
        #endif
    }

    /// The first creation failure among the pipelines of the method.
    static func creationFailure(of pipelines: [(any ComputePipelineState)?]) -> String? {
        pipelines.lazy.compactMap { $0?.creationFailure }.first
    }

    /// Why dynamic lighting cannot run, or nil when it can.
    var fallbackReason: String? {
        if usesPathTracing {
            return "Path tracing owns the lighting of this camera"
        }
        if !isSupportedPlatform {
            return "Dynamic global illumination supports Windows, Linux and macOS"
        }
        if !supportsComputePasses {
            return "This device cannot run the compute passes of dynamic global illumination"
        }
        if let pipelineFailure {
            return "A compute pass of dynamic global illumination could not be created: \(pipelineFailure)"
        }
        if !filtersFloatTextures {
            return "This device cannot filter the 32-bit float distance field of dynamic global illumination"
        }
        if usesRasterizationRateMap {
            return "Dynamic global illumination does not support a rasterization rate map"
        }
        return nil
    }
}

extension Environment3D {
    /// Whether the camera or the project asks for dynamic lighting, whether or not it can run.
    func requestsDynamicGlobalIllumination(projectDefault: GlobalIlluminationProjectDefault3D) -> Bool {
        (globalIllumination == .projectDefault ? projectDefault.method : globalIllumination) == .dynamic
    }

    /// The method that runs for this camera: off or dynamic.
    /// Path tracing owns the view's lighting when it is enabled.
    func resolvedGlobalIllumination(projectDefault: GlobalIlluminationProjectDefault3D) -> GlobalIlluminationMethod3D {
        !pathTracing.isEnabled && requestsDynamicGlobalIllumination(projectDefault: projectDefault) ? .dynamic : .off
    }
}

/// Copies the project default into the render world. An application may change it at runtime.
@System
func ExtractGlobalIlluminationProjectDefault3D(
    _ source: Extract<Res<GlobalIlluminationProjectDefault3D>>,
    _ extracted: ResMut<GlobalIlluminationProjectDefault3D>
) {
    extracted.method = source().wrappedValue.method
}
