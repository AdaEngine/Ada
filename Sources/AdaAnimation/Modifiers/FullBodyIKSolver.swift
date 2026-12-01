import Math

struct FullBodyIKSolver: Sendable {
    private struct Score {
        var pinError: Float = 0
        var pinCost: Double = 0
        var goalError: Float = 0
        var goalCost: Double = 0

        var isFinite: Bool { pinError.isFinite && pinCost.isFinite && goalError.isFinite && goalCost.isFinite }
        var converged: Bool { pinError <= 1 && goalError <= 1 }

        func improves(_ previous: Self) -> Bool {
            guard isFinite else {
                return false
            }
            if previous.pinError > 1 {
                return pinError <= 1 || pinCost < previous.pinCost - 1e-12
            }
            return pinError <= 1 && goalCost < previous.goalCost - 1e-12
        }
    }

    let definition: CompiledFullBodyRig
    private let translationColumns: Int
    private var leastSquares: DampedLeastSquares
    private var originalRotations: [Quat]
    private var previousRotations: [Quat]
    private var axes: [Transform3D]
    private var targets: [AnimationRigGraph.Target?]
    private var markers: [String?]
    private var activeJoints: Set<Int> = []
    private var scale: Float = 1
    private var positionTolerance: Float = 1e-5

    init(_ definition: CompiledFullBodyRig) {
        self.definition = definition
        let jointCount = definition.movableJoints.count
        translationColumns = definition.graph.solver.rootMode == .movable ? 3 : 0
        leastSquares = DampedLeastSquares(rows: definition.goals.count * 6, columns: translationColumns + jointCount * 3)
        originalRotations = Array(repeating: .identity, count: jointCount)
        previousRotations = Array(repeating: .identity, count: jointCount)
        axes = Array(repeating: .identity, count: jointCount)
        targets = Array(repeating: nil, count: definition.goals.count)
        markers = Array(repeating: nil, count: definition.goals.count)
        for (offset, index) in definition.movableJoints.enumerated() {
            let stiffness = definition.settings[index]?.stiffness ?? 0
            for axis in 0..<3 { leastSquares.mobility[translationColumns + 3 * offset + axis] = Double(1 - stiffness) }
        }
    }

    mutating func apply(
        rig: SkeletalRig,
        sampled: [AnimationRigGraph.Target],
        inputs: [String: AnimationRigControlInput],
        poses: inout [SkeletalJointPose],
        locals: inout [Transform3D],
        globals: inout [Transform3D],
        diagnostics: inout [AnimationRigDiagnostic]
    ) {
        diagnostics.removeAll(keepingCapacity: true)
        guard !definition.bypassed, !definition.goals.isEmpty else {
            return
        }
        activeJoints.removeAll(keepingCapacity: true)
        var restLength: Float = 0
        for (index, goal) in definition.goals.enumerated() {
            let control = definition.graph.controls[goal.control]
            let target = inputs[control.id].map(\.target) ?? sampled[goal.control]
            targets[index] = target.flatMap { $0.isValid ? $0 : nil }
            markers[index] = inputs[control.id]?.markerID
            if targets[index] != nil && (goal.configuration.positionWeight > 0 || goal.configuration.rotationWeight > 0) {
                activeJoints.formUnion(goal.ancestors)
                restLength = max(restLength, goal.restLength)
            }
        }
        guard !activeJoints.isEmpty else {
            appendDiagnostics(globals: globals, into: &diagnostics)
            return
        }
        activeJoints.formUnion(definition.rootAncestors)
        scale = restLength > 1e-5 ? restLength : 1
        positionTolerance = definition.graph.solver.positionTolerance ?? max(1e-5, 0.002 * restLength)
        if let joint = definition.affected.first(where: { activeJoints.contains($0) && (!IKMath.supported(locals[$0]) || !IKMath.supported(globals[$0])) }) {
            appendDiagnostics(globals: globals, override: .unsupportedTransform, detail: definition.graph.binding.nodes[joint].id, into: &diagnostics)
            return
        }
        let root = definition.root
        let originalTranslation = poses[root].translation
        for (offset, joint) in definition.movableJoints.enumerated() where activeJoints.contains(joint) {
            originalRotations[offset] = poses[joint].rotation
            poses[joint].rotation = constrained(poses[joint].rotation, joint: joint, rig: rig)
        }
        rebuild(rig: rig, poses: poses, globals: &globals)
        var current = score(globals)
        for _ in 0..<definition.graph.solver.iterations where !current.converged && current.isFinite {
            let pinnedOnly = current.pinError > 1
            let rows = linearize(rig: rig, poses: poses, globals: globals, pinnedOnly: pinnedOnly)
            guard rows > 0, leastSquares.solve(rows: rows, damping: 0.018) else { break }
            let previousTranslation = poses[root].translation
            for (offset, joint) in definition.movableJoints.enumerated() { previousRotations[offset] = poses[joint].rotation }
            let accepted =
                tryStep(rig: rig, current: current, translation: previousTranslation, poses: &poses, globals: &globals)
                ?? tryBend(rig: rig, current: current, translation: previousTranslation, poses: &poses, globals: &globals)
            guard let accepted else { break }
            current = accepted
        }
        let failure: AnimationRigDiagnostic.Status? = current.isFinite ? nil : .invalidPose
        if failure != nil {
            poses[root].translation = originalTranslation
            for (offset, joint) in definition.movableJoints.enumerated() where activeJoints.contains(joint) {
                poses[joint].rotation = originalRotations[offset]
            }
        }
        IKMath.rebuild(rig: rig, poses: poses, locals: &locals, globals: &globals)
        appendDiagnostics(globals: globals, override: failure, into: &diagnostics)
    }

    private mutating func linearize(rig: SkeletalRig, poses: [SkeletalJointPose], globals: [Transform3D], pinnedOnly: Bool) -> Int {
        for (offset, joint) in definition.movableJoints.enumerated() {
            axes[offset] = rig.nodes[joint].parentIndex.map { globals[$0] } ?? .identity
            var reference = originalRotations[offset]
            if let preferred = definition.settings[joint]?.preferredBend, let rest = rig.nodes[joint].restPose?.rotation {
                reference = IKMath.multiply(rest, Quat.euler(preferred))
            }
            let offsetWeight: Float = pinnedOnly || !activeJoints.contains(joint) ? 0 : (definition.settings[joint]?.preferredBend == nil ? 0.001 : 0.035)
            let delta = Self.rotationError(from: poses[joint].rotation, to: reference) * offsetWeight
            for axis in 0..<3 { leastSquares.bias[translationColumns + 3 * offset + axis] = Double(delta[axis]) }
        }
        var row = 0
        for (index, goal) in definition.goals.enumerated() {
            guard let target = targets[index], !pinnedOnly || goal.configuration.pinned else { continue }
            let (position, rotation) = contact(goal, globals: globals)
            let priority: Float = goal.configuration.pinned && !pinnedOnly ? 12 : 1
            if goal.configuration.positionWeight > 0 {
                let weight = goal.configuration.positionWeight.squareRoot() * priority
                writeRows(row, delta: (target.position - position) / scale, point: position, goal: goal, globals: globals, weight: weight)
                row += 3
            }
            if goal.configuration.rotationWeight > 0 {
                let weight = goal.configuration.rotationWeight.squareRoot() * priority
                writeRows(row, delta: Self.rotationError(from: rotation, to: target.rotation), point: nil, goal: goal, globals: globals, weight: weight)
                row += 3
            }
        }
        return row
    }

    private mutating func writeRows(_ row: Int, delta: Vector3, point: Vector3?, goal: CompiledFullBodyRig.Goal, globals: [Transform3D], weight: Float) {
        for axis in 0..<3 { leastSquares.error[row + axis] = Double(delta[axis]) * Double(weight) }
        for axis in 0..<translationColumns {
            var direction = Vector3.zero
            if point != nil { direction[axis] = 1 }
            leastSquares.setColumn(axis, row: row, value: direction, weight: weight)
        }
        for (offset, joint) in definition.movableJoints.enumerated() {
            for axis in 0..<3 {
                var direction = Vector3.zero
                if goal.ancestors.contains(joint) {
                    let basis = Self.axis(axis, of: axes[offset])
                    direction = point.map { basis.cross($0 - globals[joint].origin) / scale } ?? basis
                }
                leastSquares.setColumn(translationColumns + 3 * offset + axis, row: row, value: direction, weight: weight)
            }
        }
    }

    private mutating func tryStep(rig: SkeletalRig, current: Score, translation: Vector3, poses: inout [SkeletalJointPose], globals: inout [Transform3D])
        -> Score? {
        let root = definition.root
        let parent = rig.nodes[root].parentIndex.map { globals[$0] } ?? .identity
        let modelStep = translationColumns == 0 ? .zero : stepVector(at: 0)
        var amount = min(1, 0.2 / max(0.2, IKMath.length(modelStep)))
        for offset in definition.movableJoints.indices {
            let step = stepVector(at: translationColumns + 3 * offset)
            amount = min(amount, 0.3 / max(0.3, IKMath.length(step)))
        }
        for _ in 0..<8 {
            if translationColumns != 0 {
                let local = (parent.inverse * Vector4(modelStep * (amount * scale), 0)).xyz
                poses[root].translation = translation + local
            }
            for (offset, joint) in definition.movableJoints.enumerated() where activeJoints.contains(joint) {
                let step = stepVector(at: translationColumns + 3 * offset)
                let length = IKMath.length(step)
                let change = length > 1e-8 ? Quat(axis: step / length, angle: length * amount) : .identity
                let rotation = IKMath.multiply(change, previousRotations[offset])
                poses[joint].rotation = constrained(rotation, joint: joint, rig: rig)
            }
            rebuild(rig: rig, poses: poses, globals: &globals)
            let candidate = score(globals)
            if candidate.improves(current) {
                return candidate
            }
            amount *= 0.5
        }
        poses[root].translation = translation
        for (offset, joint) in definition.movableJoints.enumerated() { poses[joint].rotation = previousRotations[offset] }
        rebuild(rig: rig, poses: poses, globals: &globals)
        return nil
    }

    private func rebuild(rig: SkeletalRig, poses: [SkeletalJointPose], globals: inout [Transform3D]) {
        for index in definition.joints {
            let node = rig.nodes[index]
            let local = node.restPose == nil ? node.restMatrix : poses[index].matrix
            globals[index] = node.parentIndex.map { globals[$0] * local } ?? local
        }
    }

    private func score(_ globals: [Transform3D]) -> Score {
        var score = Score()
        for (index, goal) in definition.goals.enumerated() {
            guard let target = targets[index] else { continue }
            let (positionError, rotationError) = errors(goal, target: target, globals: globals)
            let relative = max((positionError ?? 0) / positionTolerance, (rotationError ?? 0) / definition.graph.solver.rotationTolerance)
            let position = Double(positionError ?? 0) / Double(scale)
            let rotation = Double(rotationError ?? 0)
            let cost = position * position * Double(goal.configuration.positionWeight) + rotation * rotation * Double(goal.configuration.rotationWeight)
            if goal.configuration.pinned {
                score.pinError = max(relative, score.pinError)
                score.pinCost += cost
            } else {
                score.goalError = max(relative, score.goalError)
                score.goalCost += cost
            }
        }
        return score
    }

    private func errors(_ goal: CompiledFullBodyRig.Goal, target: AnimationRigGraph.Target, globals: [Transform3D]) -> (Float?, Float?) {
        let (position, rotation) = contact(goal, globals: globals)
        return (
            goal.configuration.positionWeight > 0 ? IKMath.length(target.position - position) : nil,
            goal.configuration.rotationWeight > 0 ? IKMath.length(Self.rotationError(from: rotation, to: target.rotation)) : nil
        )
    }

    private func appendDiagnostics(
        globals: [Transform3D],
        override: AnimationRigDiagnostic.Status? = nil,
        detail: String? = nil,
        into diagnostics: inout [AnimationRigDiagnostic]
    ) {
        for (index, goal) in definition.goals.enumerated() {
            let id = definition.graph.controls[goal.control].id
            if goal.configuration.positionWeight == 0 && goal.configuration.rotationWeight == 0 {
                diagnostics.append(.init(id: id, status: .disabled, positionError: nil, rotationError: nil))
                continue
            }
            guard let target = targets[index] else {
                diagnostics.append(.init(id: id, status: .invalidTarget, positionError: nil, rotationError: nil, detail: markers[index]))
                continue
            }
            if let override {
                diagnostics.append(.init(id: id, status: override, positionError: nil, rotationError: nil, detail: detail))
                continue
            }
            let (position, rotation) = errors(goal, target: target, globals: globals)
            let reached = (position ?? 0) <= positionTolerance && (rotation ?? 0) <= definition.graph.solver.rotationTolerance
            diagnostics.append(.init(id: id, status: reached ? .solved : .iterationLimit, positionError: position, rotationError: rotation))
        }
    }

    private func contact(_ goal: CompiledFullBodyRig.Goal, globals: [Transform3D]) -> (Vector3, Quat) {
        let matrix = globals[goal.joint]
        let offset = goal.configuration.offset
        let position = (matrix * Vector4(offset.position, 1)).xyz
        return (position, IKMath.multiply(IKMath.orientation(matrix), offset.rotation))
    }

    private func constrained(_ rotation: Quat, joint: Int, rig: SkeletalRig) -> Quat {
        guard let setting = definition.settings[joint], let rest = rig.nodes[joint].restPose?.rotation,
            setting.x != .free || setting.y != .free || setting.z != .free
        else { return rotation }
        let frame = Transform3D(quat: IKMath.multiply(Self.inverse(rest), rotation))
        let sineX = min(1, max(-1, -frame[2, 1]))
        let cosineX = max(0, 1 - sineX * sineX).squareRoot()
        let angles = Vector3(
            atan2(sineX, cosineX),
            cosineX > 1e-5 ? atan2(frame[2, 0], frame[2, 2]) : atan2(-frame[0, 2], frame[0, 0]),
            cosineX > 1e-5 ? atan2(frame[0, 1], frame[1, 1]) : 0
        )
        let limited = Vector3(Self.clamped(angles.x, to: setting.x), Self.clamped(angles.y, to: setting.y), Self.clamped(angles.z, to: setting.z))
        return IKMath.multiply(rest, Quat.euler(limited))
    }

    private static func clamped(_ value: Float, to limit: AnimationRigGraph.BoneSetting.Limit) -> Float {
        guard let range = limit.range else {
            return value
        }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    private static func inverse(_ quat: Quat) -> Quat { Quat(x: -quat.x, y: -quat.y, z: -quat.z, w: quat.w) }

    private static func rotationError(from current: Quat, to target: Quat) -> Vector3 {
        let delta = IKMath.multiply(target, inverse(current))
        let axis = Vector3(delta.x, delta.y, delta.z) * (delta.w < 0 ? -1 : 1)
        let length = IKMath.length(axis)
        return length > 1e-8 ? axis * (2 * atan2(length, abs(delta.w)) / length) : axis * 2
    }

    private static func axis(_ index: Int, of matrix: Transform3D) -> Vector3 {
        IKMath.unit(index == 0 ? matrix.x.xyz : index == 1 ? matrix.y.xyz : matrix.z.xyz)
    }

    private func stepVector(at column: Int) -> Vector3 { Vector3(leastSquares.step[column], leastSquares.step[column + 1], leastSquares.step[column + 2]) }
}

extension FullBodyIKSolver {
    /// A compressed straight chain can have zero first-order motion toward its target.
    /// Opposite rotations at two pivots create a bend while cancelling most lateral displacement.
    private mutating func tryBend(rig: SkeletalRig, current: Score, translation: Vector3, poses: inout [SkeletalJointPose], globals: inout [Transform3D])
        -> Score? {
        for (index, goal) in definition.goals.enumerated() {
            guard let target = targets[index], goal.configuration.positionWeight > 0, current.pinError <= 1 || goal.configuration.pinned else { continue }
            let point = (globals[goal.joint] * Vector4(goal.configuration.offset.position, 1)).xyz
            var hinge: (offset: Int, lever: Vector3, length: Float)?
            for offset in definition.movableJoints.indices.reversed() {
                let joint = definition.movableJoints[offset]
                guard goal.ancestors.contains(joint) else { continue }
                let pivot = globals[joint].origin
                let lever = point - pivot
                let length = IKMath.length(lever)
                guard length > 1e-6 else { continue }
                guard let hinge else {
                    hinge = (offset, lever, length)
                    continue
                }
                guard length > hinge.length + 1e-6, IKMath.length(target.position - pivot) < length,
                    abs(IKMath.unit(lever).dot(IKMath.unit(hinge.lever))) > 0.995
                else { continue }
                let bend = IKMath.perpendicular(IKMath.unit(lever))
                for sign: Float in [1, -1] {
                    for column in leastSquares.step.indices { leastSquares.step[column] = 0 }
                    let upperMobility = leastSquares.mobility[translationColumns + 3 * offset]
                    let lowerMobility = leastSquares.mobility[translationColumns + 3 * hinge.offset]
                    let mobility = Float(min(upperMobility, lowerMobility))
                    let angle = min(0.15, 0.26 * hinge.length / length) * sign * mobility
                    seed(offset: offset, axis: bend, angle: angle)
                    seed(offset: hinge.offset, axis: bend, angle: -angle * length / hinge.length)
                    if let accepted = tryStep(rig: rig, current: current, translation: translation, poses: &poses, globals: &globals) {
                        return accepted
                    }
                }
                break
            }
        }
        return nil
    }

    private mutating func seed(offset: Int, axis: Vector3, angle: Float) {
        let column = translationColumns + 3 * offset
        for component in 0..<3 { leastSquares.step[column + component] = axis.dot(Self.axis(component, of: axes[offset])) * angle }
    }
}
