# Public surface

Names may be refined during implementation; behavior may not.

```swift
public enum GlobalIlluminationMethod3D: String, Codable, Sendable, CaseIterable {
    case projectDefault, off, dynamic
}

public enum GlobalIlluminationDebugView3D: String, Codable, Sendable, CaseIterable {
    case none, distanceField, skyVisibility
}

// Environment3D
public var globalIllumination: GlobalIlluminationMethod3D          // .projectDefault
public var globalIlluminationDebugView: GlobalIlluminationDebugView3D  // .none

// Main-world resource, extracted to the render world.
public struct GlobalIlluminationProjectDefault3D: Resource, Sendable {
    public var method: GlobalIlluminationMethod3D                  // .off
}

// Opts an entity and its descendants out of occlusion.
@Component public struct GlobalIlluminationOccluder3D: Codable, Sendable {
    public var isOccluder: Bool
}

// Render-world resource.
public final class Render3DGlobalIlluminationStatistics: Resource, Sendable {
    public var snapshots: [String: Snapshot] { get }              // keyed by camera entity id
}

// AdaRender
public var depth: Int  // TextureDescriptor, default 1; used by .texture3D
```

`GlobalIlluminationProjectDefault3D.method` set to `projectDefault` behaves as `off`.

Serialization: `Environment3D` adds the keys `globalIllumination` and `globalIlluminationDebugView`.
Both are optional when decoding.
