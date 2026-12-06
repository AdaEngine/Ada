import AdaApp
import AdaECS
import AdaRender
import Synchronization

/// The dynamic global illumination method a camera asks for.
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
    case none, distanceField, skyVisibility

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

/// Opts an entity and its descendants out of dynamic lighting occlusion.
@Component
public struct GlobalIlluminationOccluder3D: Codable, Sendable {
    public var isOccluder: Bool

    public init(isOccluder: Bool = true) {
        self.isOccluder = isOccluder
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isOccluder = try container.decodeIfPresent(Bool.self, forKey: .isOccluder) ?? true
    }

    private enum CodingKeys: CodingKey {
        case isOccluder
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
        /// Placements over the instance budget; the farthest are dropped first.
        public var droppedInstances = 0
        /// GPU memory held for the view, including the shared mesh data.
        public var memoryBytes = 0
        /// Volume bricks written in the last frame.
        public var updatedBricks = 0
    }

    private let state = Mutex<[String: Snapshot]>([:])

    public init() {}

    /// Snapshots keyed by the camera's entity identifier.
    public var snapshots: [String: Snapshot] {
        state.withLock { $0 }
    }

    func record(_ snapshot: Snapshot, view: Entity.ID) {
        state.withLock { $0["\(view)"] = snapshot }
    }

    func retain(_ views: Set<Entity.ID>) {
        let keys = Set(views.map { "\($0)" })
        state.withLock { state in
            state = state.filter { keys.contains($0.key) }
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
