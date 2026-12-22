import AdaAssets
import AdaECS
import Synchronization

/// Collects issued commands for the current SceneView game output when Studio requests them.
@_spi(AdaEngine)
public final class PlaytestRenderMetrics: Resource, Sendable {
    public struct Snapshot: Equatable, Sendable {
        public private(set) var drawCommands = 0
        public private(set) var hasPartialGeometry = false
        private var knownTriangles: Int?
        private var knownVertexReferences: Int?

        /// Primitives submitted before GPU visibility, or nil if all triangle data is unknown.
        public var submittedTriangles: Int? { drawCommands == 0 ? 0 : knownTriangles }

        /// Non-indexed vertices and indexed vertex references, including instances.
        public var submittedVertexReferences: Int? { drawCommands == 0 ? 0 : knownVertexReferences }

        mutating func recordDirect(_ primitive: IndexPrimitive, elements: Int, instances: Int, isIndexed: Bool) {
            drawCommands += 1
            if let references = Self.add(elements, instances: instances, to: knownVertexReferences) {
                knownVertexReferences = references
            } else {
                hasPartialGeometry = true
            }
            let triangles: Int
            switch primitive {
            case .triangle:
                triangles = elements / 3
            case .triangleStrip:
                // Index-buffer restart values can split an indexed strip on the device.
                guard !isIndexed else {
                    hasPartialGeometry = true
                    return
                }
                triangles = max(0, elements - 2)
            case .line, .lineStrip, .points:
                triangles = 0
            }
            if let triangles = Self.add(triangles, instances: instances, to: knownTriangles) {
                knownTriangles = triangles
            } else {
                hasPartialGeometry = true
            }
        }

        mutating func recordIndirect() {
            drawCommands += 1
            hasPartialGeometry = true
        }

        mutating func merge(_ other: Self) {
            drawCommands += other.drawCommands
            hasPartialGeometry = hasPartialGeometry || other.hasPartialGeometry
            if let triangles = other.knownTriangles {
                if let total = Self.add(triangles, to: knownTriangles) {
                    knownTriangles = total
                } else {
                    hasPartialGeometry = true
                }
            }
            if let vertexReferences = other.knownVertexReferences {
                if let total = Self.add(vertexReferences, to: knownVertexReferences) {
                    knownVertexReferences = total
                } else {
                    hasPartialGeometry = true
                }
            }
        }

        private static func add(_ count: Int, instances: Int = 1, to existing: Int?) -> Int? {
            let (total, productOverflow) = count.multipliedReportingOverflow(by: instances)
            let (sum, sumOverflow) = total.addingReportingOverflow(existing ?? 0)
            return productOverflow || sumOverflow ? nil : sum
        }
    }

    private struct Entry {
        weak var texture: RenderTexture?
        let sequence: UInt64
        var counts: Snapshot?
        var cameraOrder: [Entity.ID]?
    }

    private struct State {
        var isEnabled = false
        var recordsCameraOrder = false
        var sequence: UInt64 = 0
        var countsGeneration: UInt64 = 0
        var cameraGeneration: UInt64 = 0
        var entries: [ObjectIdentifier: Entry] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    /// The current session discards previous samples whenever collection is enabled or disabled.
    public var isEnabled: Bool {
        get { state.withLock { $0.isEnabled } }
        set {
            state.withLock { state in
                guard state.isEnabled != newValue else {
                    return
                }
                state.isEnabled = newValue
                state.countsGeneration &+= 1
                if state.recordsCameraOrder {
                    for id in state.entries.keys { state.entries[id]?.counts = nil }
                } else {
                    state.entries.removeAll()
                }
            }
        }
    }

    /// Camera order is sampled only while Studio is in a scene inspection mode.
    public var recordsCameraOrder: Bool {
        get { state.withLock { $0.recordsCameraOrder } }
        set {
            state.withLock { state in
                guard state.recordsCameraOrder != newValue else {
                    return
                }
                state.recordsCameraOrder = newValue
                state.cameraGeneration &+= 1
                if state.isEnabled {
                    for id in state.entries.keys { state.entries[id]?.cameraOrder = nil }
                } else {
                    state.entries.removeAll()
                }
            }
        }
    }

    /// The source cameras in the same order as their subgraphs for the displayed texture.
    public func renderedCameraOrder(for texture: Texture2D) -> [Entity.ID]? {
        state.withLock { state in
            let entry = state.entries[ObjectIdentifier(texture)]
            return entry?.texture === texture ? entry?.cameraOrder : nil
        }
    }

    /// Looks up the issued counts associated with the texture delivered by SceneView.
    public func snapshot(for texture: Texture2D) -> Snapshot? {
        state.withLock { state in
            let entry = state.entries[ObjectIdentifier(texture)]
            return entry?.texture === texture ? entry?.counts : nil
        }
    }

    struct Frame: Resource, Sendable {
        private let owner: PlaytestRenderMetrics
        private let texture: RenderTexture
        private let sequence: UInt64
        private let countsGeneration: UInt64?
        private let cameraGeneration: UInt64?
        var recordsCounts: Bool { countsGeneration != nil }
        var recordsCameraOrder: Bool { cameraGeneration != nil }

        init(owner: PlaytestRenderMetrics, texture: RenderTexture, sequence: UInt64, countsGeneration: UInt64?, cameraGeneration: UInt64?) {
            self.owner = owner
            self.texture = texture
            self.sequence = sequence
            self.countsGeneration = countsGeneration
            self.cameraGeneration = cameraGeneration
        }

        func recordCameras(_ cameras: [Entity]) {
            let cameraOrder = cameras.compactMap { entity -> Entity.ID? in
                guard let camera = entity.components[Camera.self], case let .texture(handle) = camera.renderTarget,
                      handle.asset === texture
                else { return nil }
                return entity.components[ExtractedCameraSource.self]?.entityId
            }
            owner.state.withLock { state in
                let id = ObjectIdentifier(texture)
                guard cameraGeneration == state.cameraGeneration, state.entries[id]?.sequence == sequence else {
                    return
                }
                state.entries[id]?.cameraOrder = cameraOrder
            }
        }

        func finish(_ snapshot: Snapshot) {
            owner.state.withLock { state in
                let id = ObjectIdentifier(texture)
                guard countsGeneration == state.countsGeneration, state.entries[id]?.sequence == sequence else {
                    return
                }
                state.entries[id]?.counts = snapshot
            }
        }
    }

    final class Recorder: Sendable {
        private let counts = Mutex(Snapshot())

        var snapshot: Snapshot { counts.withLock { $0 } }

        func merge(_ snapshot: Snapshot) {
            counts.withLock { $0.merge(snapshot) }
        }
    }

    func beginFrame(for texture: RenderTexture) -> Frame? {
        state.withLock { state in
            guard state.isEnabled || state.recordsCameraOrder else {
                return nil
            }
            let id = ObjectIdentifier(texture)
            if state.entries[id]?.texture == nil {
                state.entries = state.entries.filter { $0.value.texture != nil }
            }
            state.sequence &+= 1
            state.entries[id] = Entry(texture: texture, sequence: state.sequence)
            return Frame(
                owner: self,
                texture: texture,
                sequence: state.sequence,
                countsGeneration: state.isEnabled ? state.countsGeneration : nil,
                cameraGeneration: state.recordsCameraOrder ? state.cameraGeneration : nil
            )
        }
    }
}
