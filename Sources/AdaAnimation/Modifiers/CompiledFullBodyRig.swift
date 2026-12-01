import Math

struct CompiledFullBodyRig: Sendable {
    struct Goal: Sendable {
        let configuration: AnimationRigGraph.Effector
        let control: Int
        let joint: Int
        let ancestors: Set<Int>
        let restLength: Float
    }

    let graph: AnimationRigGraph
    let bypassed: Bool
    let root: Int
    let joints: [Int]
    let movableJoints: [Int]
    let affected: [Int]
    let rootAncestors: [Int]
    let goals: [Goal]
    let settings: [Int: AnimationRigGraph.BoneSetting]

    init(graph: AnimationRigGraph, rig: SkeletalRig) throws {
        self.graph = graph
        let bypassed = try Self.validateGraph(graph)
        self.bypassed = bypassed
        let binding = graph.binding
        guard binding.isCompatible(with: rig), Set(binding.nodes.map(\.id)).count == binding.nodes.count else {
            throw AnimationRigGraphError.incompatibleRig
        }
        let indices = Dictionary(uniqueKeysWithValues: binding.nodes.enumerated().map { ($0.element.id, $0.offset) })
        let controls = try Self.controlIndices(graph.controls)
        let solver = graph.solver
        guard let root = indices[solver.root], rig.nodes[root].restPose != nil, (1...64).contains(solver.iterations),
            solver.positionTolerance.map({ $0.isFinite && $0 > 0 }) ?? true, solver.rotationTolerance.isFinite, solver.rotationTolerance > 0,
            solver.rotationTolerance <= .pi
        else { throw AnimationRigGraphError.invalidSolver }
        self.root = root
        let excluded = try Self.exclusions(solver, indices: indices, rig: rig, root: root)
        let settings = try Self.boneSettings(solver, indices: indices, rig: rig, root: root, excluded: excluded)
        self.settings = settings

        let poses = rig.nodes.map { $0.restPose ?? .init() }
        var globals = Array(repeating: Transform3D.identity, count: poses.count)
        var locals = globals
        IKMath.rebuild(rig: rig, poses: poses, locals: &locals, globals: &globals)
        var involved = Set([root])
        var usedBones = Set<Int>()
        var usedControls = Set<Int>()
        var compiledGoals: [Goal] = []
        for effector in solver.effectors {
            guard let control = controls[effector.control], usedControls.insert(control).inserted, effector.offset.isValid,
                (0...1).contains(effector.positionWeight), (0...1).contains(effector.rotationWeight)
            else { throw AnimationRigGraphError.invalidControl(effector.control) }
            guard let index = indices[effector.bone], usedBones.insert(index).inserted, !excluded.contains(index),
                let path = Self.path(from: index, to: root, in: rig)
            else { throw AnimationRigGraphError.invalidBone(effector.bone) }
            let contact = (globals[index] * Vector4(effector.offset.position, 1)).xyz
            var length = IKMath.length(contact - globals[index].origin)
            for (child, parent) in zip(path, path.dropFirst()) { length += IKMath.length(globals[child].origin - globals[parent].origin) }
            guard length.isFinite else { throw AnimationRigGraphError.invalidBone(effector.bone) }
            let ancestors = Set(path)
            if effector.positionWeight > 0 || effector.rotationWeight > 0 { involved.formUnion(ancestors) }
            compiledGoals.append(.init(configuration: effector, control: control, joint: index, ancestors: ancestors, restLength: length))
        }
        let joints = rig.evaluationOrder.filter(involved.contains)
        guard joints.count <= 128 else { throw AnimationRigGraphError.limitExceeded }
        let movableJoints = joints.filter { index in
            !excluded.contains(index) && settings[index]?.stiffness != 1 && (index != root || solver.rootMode == .movable)
        }
        let channels = compiledGoals.reduce(0) { count, goal in
            count + (goal.configuration.positionWeight > 0 ? 3 : 0) + (goal.configuration.rotationWeight > 0 ? 3 : 0)
        }
        let degrees = movableJoints.count * 3 + (solver.rootMode == .movable ? 3 : 0)
        guard solver.iterations * channels * channels * (degrees + channels) <= 16_777_216 else { throw AnimationRigGraphError.limitExceeded }
        var parent: Int? = rig.nodes[root].parentIndex
        var rootAncestors: [Int] = []
        while let index = parent {
            involved.insert(index)
            rootAncestors.append(index)
            parent = rig.nodes[index].parentIndex
        }
        let affected = rig.evaluationOrder.filter(involved.contains)
        for index in affected where !IKMath.supported(locals[index]) || !IKMath.supported(globals[index]) {
            throw AnimationRigGraphError.invalidBone(binding.nodes[index].id)
        }
        for index in movableJoints where rig.nodes[index].restPose == nil { throw AnimationRigGraphError.invalidBone(binding.nodes[index].id) }
        self.joints = joints
        self.movableJoints = movableJoints
        self.affected = affected
        self.rootAncestors = rootAncestors
        self.goals = compiledGoals.sorted { graph.controls[$0.control].id < graph.controls[$1.control].id }
    }

    private static func validateGraph(_ graph: AnimationRigGraph) throws -> Bool {
        guard graph.version == 1 else { throw AnimationRigGraphError.unsupportedVersion(graph.version) }
        guard !graph.id.isEmpty, graph.id.utf8.count <= 256, graph.nodePositions.values.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
            graph.wires.count <= 3, AnimationRigGraph.invalidWireInputs(in: graph.wires).isEmpty
        else { throw AnimationRigGraphError.invalidGraph }
        return graph.wires.contains { $0.to == .outputPose && $0.from == .basePose }
    }

    private static func controlIndices(_ controls: [AnimationRigGraph.Control]) throws -> [String: Int] {
        guard controls.count <= 64 else { throw AnimationRigGraphError.limitExceeded }
        var result: [String: Int] = [:]
        for (index, control) in controls.enumerated() {
            guard !control.id.isEmpty, control.id.utf8.count <= 256, !control.name.isEmpty, control.name.utf8.count <= 256, control.target.isValid,
                result.updateValue(index, forKey: control.id) == nil
            else { throw AnimationRigGraphError.invalidControl(control.id) }
        }
        return result
    }

    private static func exclusions(_ solver: AnimationRigGraph.Solver, indices: [String: Int], rig: SkeletalRig, root: Int) throws -> Set<Int> {
        guard solver.effectors.count <= 16, solver.excluded.count <= 128, solver.bones.count <= 128 else { throw AnimationRigGraphError.limitExceeded }
        var excluded = Set<Int>()
        for name in solver.excluded {
            guard let index = indices[name], index != root, path(from: index, to: root, in: rig) != nil, excluded.insert(index).inserted else {
                throw AnimationRigGraphError.invalidBone(name)
            }
        }
        return excluded
    }

    private static func boneSettings(_ solver: AnimationRigGraph.Solver, indices: [String: Int], rig: SkeletalRig, root: Int, excluded: Set<Int>) throws
        -> [Int: AnimationRigGraph.BoneSetting] {
        var result: [Int: AnimationRigGraph.BoneSetting] = [:]
        for setting in solver.bones {
            guard let index = indices[setting.bone], !excluded.contains(index), path(from: index, to: root, in: rig) != nil,
                (0...1).contains(setting.stiffness), setting.preferredBend.map(IKMath.finite) ?? true, setting.x.isValid, setting.y.isValid,
                setting.z.isValid
            else { throw AnimationRigGraphError.invalidBone(setting.bone) }
            let hasLimit = setting.x != .free || setting.y != .free || setting.z != .free
            guard !hasLimit || (setting.stiffness < 1 && (index != root || solver.rootMode == .movable)), result.updateValue(setting, forKey: index) == nil
            else { throw AnimationRigGraphError.invalidBone(setting.bone) }
        }
        return result
    }

    private static func path(from index: Int, to root: Int, in rig: SkeletalRig) -> [Int]? {
        var path: [Int] = []
        var current: Int? = index
        while let node = current {
            path.append(node)
            if node == root {
                return path
            }
            current = rig.nodes[node].parentIndex
        }
        return nil
    }
}
