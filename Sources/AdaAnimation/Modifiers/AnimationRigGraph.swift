import Foundation
import Math

/// A reusable graph evaluated after the animation pose and ordered pose modifiers.
public struct AnimationRigGraph: Codable, Equatable, Sendable {
    public static let maximumEncodedBytes = 1_048_576

    public enum Node: String, Codable, CaseIterable, Sendable { case basePose, controls, fullBodyIK, output }
    public enum Input: String, Codable, Sendable { case solverPose, solverControls, outputPose }
    public enum Shape: String, Codable, CaseIterable, Sendable { case ring, box, diamond }
    public enum RootMode: String, Codable, CaseIterable, Sendable { case movable, fixed }

    public struct Wire: Codable, Equatable, Sendable {
        public var from: Node
        public var to: Input

        public init(from: Node, to: Input) {
            self.from = from
            self.to = to
        }
    }

    public struct Target: Codable, Equatable, Sendable {
        public var position: Vector3
        public var rotation: Quat

        public init(position: Vector3 = .zero, rotation: Quat = .identity) {
            self.position = position
            self.rotation = rotation
        }

        /// Extracts the rigid part of a supported model-space transform.
        public init?(matrix: Transform3D) {
            guard IKMath.supported(matrix) else {
                return nil
            }
            self.init(position: matrix.origin, rotation: IKMath.orientation(matrix))
        }

        public var matrix: Transform3D { .init(translation: position, rotation: rotation, scale: Vector3(1)) }

        var isValid: Bool { IKMath.finite(position) && rotation.squaredLength.isFinite && abs(rotation.squaredLength - 1) < 0.001 }
    }

    public struct Control: Identifiable, Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var shape: Shape
        public var target: Target

        public init(id: String = UUID().uuidString, name: String, shape: Shape = .ring, target: Target = .init()) {
            self.id = id
            self.name = name
            self.shape = shape
            self.target = target
        }
    }

    public struct Effector: Codable, Equatable, Sendable {
        public var control: String
        public var bone: String
        public var offset: Target
        public var positionWeight: Float
        public var rotationWeight: Float
        public var pinned: Bool

        public init(control: String, bone: String, offset: Target = .init(), positionWeight: Float = 1, rotationWeight: Float = 0, pinned: Bool = false) {
            self.control = control
            self.bone = bone
            self.offset = offset
            self.positionWeight = positionWeight
            self.rotationWeight = rotationWeight
            self.pinned = pinned
        }
    }

    /// Limits and preferred bends are radians about rest-local axes in Z, X, Y order.
    public struct BoneSetting: Codable, Equatable, Sendable {
        public enum Limit: Codable, Equatable, Sendable {
            case free
            case locked(Float)
            case limited(minimum: Float, maximum: Float)

            var range: ClosedRange<Float>? {
                switch self {
                case .free: return nil
                case .locked(let angle): return angle.isFinite && abs(angle) <= .pi ? angle...angle : nil
                case let .limited(minimum, maximum):
                    guard minimum.isFinite, maximum.isFinite, minimum >= -.pi, maximum <= .pi, minimum <= maximum else {
                        return nil
                    }
                    return minimum...maximum
                }
            }

            var isValid: Bool { self == .free || range != nil }
        }

        public var bone: String
        public var stiffness: Float
        public var preferredBend: Vector3?
        public var x: Limit
        public var y: Limit
        public var z: Limit

        public init(bone: String, stiffness: Float = 0, preferredBend: Vector3? = nil, x: Limit = .free, y: Limit = .free, z: Limit = .free) {
            self.bone = bone
            self.stiffness = stiffness
            self.preferredBend = preferredBend
            self.x = x
            self.y = y
            self.z = z
        }
    }

    public struct Solver: Codable, Equatable, Sendable {
        public var root: String
        public var rootMode: RootMode
        public var effectors: [Effector]
        public var bones: [BoneSetting]
        public var excluded: [String]
        public var iterations: Int
        public var positionTolerance: Float?
        public var rotationTolerance: Float

        public init(
            root: String,
            rootMode: RootMode = .movable,
            effectors: [Effector] = [],
            bones: [BoneSetting] = [],
            excluded: [String] = [],
            iterations: Int = 20,
            positionTolerance: Float? = nil,
            rotationTolerance: Float = .pi / 180
        ) {
            self.root = root
            self.rootMode = rootMode
            self.effectors = effectors
            self.bones = bones
            self.excluded = excluded
            self.iterations = iterations
            self.positionTolerance = positionTolerance
            self.rotationTolerance = rotationTolerance
        }
    }

    public let version: Int
    public var id: String
    public var binding: AnimationRigBinding
    public var controls: [Control]
    public var solver: Solver
    public var wires: [Wire]
    /// Positions on the graph canvas. These do not affect evaluation.
    public var nodePositions: [Node: Vector2]

    public static let defaultWires: [Wire] = [
        .init(from: .basePose, to: .solverPose), .init(from: .controls, to: .solverControls), .init(from: .fullBodyIK, to: .outputPose),
    ]

    /// Returns the inputs that need a connection or have the wrong source, including in an incomplete editor draft.
    public static func invalidWireInputs(in wires: [Wire]) -> Set<Input> {
        let incoming = Dictionary(grouping: wires, by: \.to).mapValues { $0.map(\.from) }
        let output = incoming[.outputPose] ?? []
        let bypass = output == [.basePose]
        var invalid: Set<Input> = []
        if !bypass && output != [.fullBodyIK] { invalid.insert(.outputPose) }
        let pose = incoming[.solverPose] ?? []
        if pose != [.basePose] && !(bypass && pose.isEmpty) { invalid.insert(.solverPose) }
        let goals = incoming[.solverControls] ?? []
        if goals != [.controls] && !(bypass && goals.isEmpty) { invalid.insert(.solverControls) }
        return invalid
    }

    public struct Edit: Codable, Equatable, Sendable {
        public var controls: [Control]?
        public var solver: Solver?
        public var wires: [Wire]?
        public var nodePositions: [Node: Vector2]?

        public init(controls: [Control]? = nil, solver: Solver? = nil, wires: [Wire]? = nil, nodePositions: [Node: Vector2]? = nil) {
            self.controls = controls
            self.solver = solver
            self.wires = wires
            self.nodePositions = nodePositions
        }

        public func applying(to graph: AnimationRigGraph) -> AnimationRigGraph {
            var result = graph
            if let controls { result.controls = controls }
            if let solver { result.solver = solver }
            if let wires { result.wires = wires }
            if let nodePositions { result.nodePositions = nodePositions }
            return result
        }
    }

    public init(
        id: String = UUID().uuidString,
        binding: AnimationRigBinding,
        controls: [Control] = [],
        solver: Solver,
        wires: [Wire] = Self.defaultWires,
        nodePositions: [Node: Vector2] = [:],
        version: Int = 1
    ) {
        self.id = id
        self.binding = binding
        self.controls = controls
        self.solver = solver
        self.wires = wires
        self.nodePositions = nodePositions
        self.version = version
    }

    public func validate() throws { _ = try CompiledFullBodyRig(graph: self, rig: binding.makeRig()) }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumEncodedBytes else { throw AnimationRigGraphError.limitExceeded }
        let graph = try JSONDecoder().decode(Self.self, from: data)
        try graph.validate()
        return graph
    }

    public func encodedData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumEncodedBytes else { throw AnimationRigGraphError.limitExceeded }
        return data
    }
}

public enum AnimationRigGraphError: Error, Equatable, LocalizedError, Sendable {
    case unsupportedVersion(Int)
    case invalidGraph
    case incompatibleRig
    case invalidControl(String)
    case invalidBone(String)
    case invalidSolver
    case limitExceeded

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Unsupported 3D rig version \(version)."
        case .invalidGraph: "Connect the base pose and control set to the solver, then connect a pose to the output."
        case .incompatibleRig: "The rig asset does not match the complete model skeleton. Reassign its bone bindings."
        case .invalidControl(let id): "Invalid rig control '\(id)'. Check its identity, target and effector settings."
        case .invalidBone(let id): "Invalid rig bone '\(id)'. Check its ancestry, transform and joint settings."
        case .invalidSolver: "Check the rig solver root, iteration count and tolerances."
        case .limitExceeded: "The rig exceeds the editor's size or solver work limits."
        }
    }
}

/// An instance override. A missing target explicitly disables the control for this evaluation.
public struct AnimationRigControlInput: Sendable {
    public var target: AnimationRigGraph.Target?
    public var markerID: String?

    public init(target: AnimationRigGraph.Target?, markerID: String? = nil) {
        self.target = target
        self.markerID = markerID
    }
}

/// A rigid target in an external marker's local coordinates. Marker IDs are scene-local.
public struct AnimationRigSceneBinding: Codable, Equatable, Sendable {
    public var entity: String
    public var offset: AnimationRigGraph.Target

    public init(entity: String, offset: AnimationRigGraph.Target = .init()) {
        self.entity = entity
        self.offset = offset
    }

    public func validate() throws(AnimationRigGraphError) {
        guard !entity.isEmpty, entity.utf8.count <= 256, offset.isValid else { throw .invalidControl(entity) }
    }
}

public struct AnimationRigDiagnostic: Equatable, Sendable {
    public enum Status: String, Sendable { case solved, iterationLimit, disabled, invalidTarget, unsupportedTransform, invalidPose }

    public let id: String
    public let status: Status
    public let positionError: Float?
    public let rotationError: Float?
    public var detail: String?
}
