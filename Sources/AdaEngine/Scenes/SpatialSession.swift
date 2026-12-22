import AdaECS
import AdaInput
@_spi(Internal) import AdaRender
import AdaScene
import AdaSpatial
import AdaUI
import AdaUtils
import Math
import Observation

@MainActor
package final class SpatialSession {
    @MainActor private final class Panel {
        var spec: Attachment
        let surface: SpatialSurface
        let entity: Entity

        init(_ value: Attachment, world: World) {
            spec = value
            entity = world.spawn("AdaUI attachment")
            surface = SpatialSurface(value, entity: entity, world: world)
        }

        func visible(in world: World) -> Bool {
            guard let owner = spec.owner else {
                return true
            }
            return owner.isSpatiallyActive(in: world) && abs(matrix.determinant) > 1e-10
        }

        var matrix: Transform3D {
            let parent = spec.owner.map(SpatialHit.matrix) ?? .identity
            return parent * Transform3D(
                translation: spec.position,
                rotation: spec.rotation,
                scale: [spec.size.width, spec.size.height, 1]
            )
        }
    }

    private enum Target {
        case panel(Panel)
        case entity(Entity)
    }

    private struct Capture {
        let target: Target
        let start: Vector3
        let hand: Vector3
        var grip: SpatialGrip
        var point: Point = .zero
    }

    private let content: SpatialViewContent
    private let view: SpatialView
    private var mounted: [AnyHashable: Panel] = [:]
    private var ordered: [Panel] = []
    private var captures: [SpatialInteractor: Capture] = [:]
    private var previous = Set<SpatialInteractor>()
    private var suppressed = Set<SpatialInteractor>()
    private var stopped = false
    private var invalid = true
    private var revision = 0

    package init(_ view: SpatialView, in world: World) {
        self.view = view
        content = SpatialViewContent(world: world)
    }

    package func start() async throws {
        try await view.make(content)
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
        reconcile()
    }

    package var panels: [(RenderTexture, Transform3D)] {
        ordered.filter { $0.visible(in: content.world) }.map { ($0.surface.texture, $0.matrix) }
    }

    private func reconcile() {
        let world = content.world
        invalid = false
        let declarations = withObservationTracking {
            view.update(content)
            return view.attachments()
        } onChange: { [weak self] in
            Task { @MainActor in self?.invalid = true }
        }
        var active: [AnyHashable: Panel] = [:]
        ordered.removeAll(keepingCapacity: true)
        for value in declarations where value.isValid {
            if let parent = value.owner, parent.world !== world { continue }
            guard active[value.id] == nil else {
                RuntimeLogStore.shared.append(level: "error", label: "AdaUI", message: "Duplicate attachment ID \(value.id)")
                continue
            }
            let panel: Panel
            if let current = mounted[value.id], current.spec.size == value.size, current.spec.density == value.density {
                panel = current
                panel.spec = value
                panel.surface.update(value)
            } else {
                panel = Panel(value, world: world)
            }
            active[value.id] = panel
            ordered.append(panel)
        }
        for (key, panel) in mounted where active[key] !== panel {
            for (id, capture) in captures {
                if case .panel(let old) = capture.target, old === panel { finish(id, phase: .cancelled) }
            }
            panel.entity.removeFromWorld()
        }
        mounted = active
    }

    package func tick(delta: Float) {
        guard !stopped else {
            return
        }
        let world = content.world
        if invalid || ordered.contains(where: { $0.spec.owner.map { $0.world !== world } ?? false }) {
            reconcile()
        }
        var input = world.getResource(SpatialInput.self) ?? SpatialInput()
        route(&input)
        world.insertResource(input)
        view.frame(content, delta)
        var frame = SpatialUIFrame()
        revision &+= 1
        frame.revision = revision
        for panel in ordered {
            let surface = panel.surface
            frame.active.insert(surface.id)
            guard panel.visible(in: world) else { continue }
            if let contexts = surface.redraw(after: delta) {
                frame.contexts.append(contentsOf: contexts)
                frame.targets[surface.id] = surface.texture
            }
        }
        world.insertResource(frame)
    }

    package func interrupt() {
        for id in Array(captures.keys) { finish(id, phase: .cancelled) }
        previous.removeAll()
        suppressed.removeAll()
    }

    package func stop() {
        guard !stopped else {
            return
        }
        stopped = true
        interrupt()
        view.disappear()
        for panel in ordered { panel.entity.removeFromWorld() }
        ordered.removeAll()
        mounted.removeAll()
        content.world.insertResource(SpatialUIFrame())
    }

    private func pick(_ grip: SpatialGrip) -> Capture? {
        var best: Capture?
        var depth = Float.infinity
        let targets = view.targets()
        for entity in content.world.getEntities() {
            guard let bounds = entity.components[SpatialGrabbable.self], entity.isSpatiallyActive(in: content.world),
                  let distance = SpatialInteractionSystem.hitDistance(grip, matrix: SpatialHit.matrix(entity), bounds: bounds),
                  distance < depth else { continue }
            depth = distance
            let hit = grip.ray.map { $0.origin + $0.direction * distance } ?? grip.pose.origin
            best = targets.contains(where: { $0 === entity }) ?
                Capture(target: .entity(entity), start: hit, hand: grip.pose.origin, grip: grip) : nil
        }
        for panel in ordered where panel.visible(in: content.world) {
            guard let hit = SpatialHit.panel(grip, matrix: panel.matrix), hit.distance <= depth else { continue }
            let point = panel.surface.point(hit.uv)
            guard panel.surface.contains(point) else { continue }
            depth = hit.distance
            best = Capture(target: .panel(panel), start: .zero, hand: grip.pose.origin, grip: grip, point: point)
        }
        if case .panel = best?.target, obstructed(grip, before: depth) {
            suppressed.insert(grip.interactor)
            return nil
        }
        return best
    }

    private func route(_ input: inout SpatialInput) {
        let active = Set(input.grips.map(\.interactor))
        for (id, capture) in captures {
            switch capture.target {
            case .entity(let entity):
                if !entity.isSpatiallyActive(in: content.world) || entity.components[SpatialGrabbable.self] == nil
                    || !view.targets().contains(where: { $0 === entity }) || !(abs(SpatialHit.matrix(entity).determinant) > 1e-10) {
                    finish(id, phase: .cancelled)
                }
            case .panel(let panel):
                if !panel.visible(in: content.world) { finish(id, phase: .cancelled) }
            }
        }
        for (grip, phase) in input.transitions {
            let id = grip.interactor
            if phase == .began {
                if previous.insert(id).inserted { begin(grip) }
            } else {
                captures[id]?.grip = grip
                finish(id, phase: phase)
                previous.remove(id)
                suppressed.remove(id)
            }
        }
        for id in Array(captures.keys) where !active.contains(id) {
            finish(id, phase: .cancelled)
        }
        suppressed.formIntersection(active)
        for grip in input.grips {
            let id = grip.interactor
            if !previous.contains(id) {
                begin(grip)
            } else if var capture = captures[id] {
                capture.grip = grip
                dispatch(&capture, phase: .changed)
                captures[id] = capture
            }
        }
        previous = active
        input.transitions.removeAll()
        input.grips.removeAll { captures[$0.interactor] != nil || suppressed.contains($0.interactor) }
    }

    private func begin(_ grip: SpatialGrip) {
        guard var capture = pick(grip) else {
            return
        }
        let taken = captures.values.contains { other in
            switch (capture.target, other.target) {
            case let (.panel(a), .panel(b)): a === b
            case let (.entity(a), .entity(b)): a === b
            default: false
            }
        }
        guard !taken else {
            suppressed.insert(grip.interactor)
            return
        }
        dispatch(&capture, phase: .began)
        captures[grip.interactor] = capture
    }

    private func finish(_ id: SpatialInteractor, phase: SpatialPhase) {
        guard var capture = captures.removeValue(forKey: id) else {
            return
        }
        dispatch(&capture, phase: phase)
        suppressed.insert(id)
    }

    private func dispatch(_ capture: inout Capture, phase: SpatialPhase) {
        let grip = capture.grip
        switch capture.target {
        case .entity(let target):
            let valid = target.world === content.world && target.isActive
            let event = SpatialDragEvent(
                phase: valid ? phase : .cancelled,
                target: target,
                grip: grip,
                start: capture.start,
                location: capture.start + (grip.pose.origin - capture.hand)
            )
            view.drag(event)
        case .panel(let panel):
            let surface = panel.surface
            let hit = SpatialHit.panel(grip, matrix: panel.matrix, captured: phase == .changed)
            if let hit { capture.point = surface.point(hit.uv) }
            let mouse: MouseEvent.Phase = switch phase {
            case .began: .began
            case .changed: .changed
            case .ended:
                if case .panel(let front) = pick(grip)?.target, front === panel {
                    .ended
                } else {
                    .cancelled
                }
            case .cancelled: .cancelled
            }
            surface.send(mouse, at: capture.point)
        }
    }
}

private extension Entity {
    func isSpatiallyActive(in world: World) -> Bool {
        var next: Entity? = self
        while let current = next {
            guard current.world === world, current.isActive else {
                return false
            }
            next = current.parent
        }
        return true
    }
}

private extension SpatialSession {
    // Match opaque scene depth for system selections. Only inspect triangles on
    // press/release, and only for bounds between the ray origin and the control.
    func obstructed(_ grip: SpatialGrip, before depth: Float) -> Bool {
        guard let ray = grip.ray else {
            return false
        }
        for entity in content.world.getEntities() {
            guard let mesh = entity.components[Mesh3DComponent.self], entity.isSpatiallyActive(in: content.world) else { continue }
            let matrix = SpatialHit.matrix(entity)
            let bounds = mesh.mesh.bounds
            let extent = bounds.halfExtents + Vector3(0.00001)
            let box = SpatialGrabbable(halfExtents: extent, center: bounds.center)
            guard let near = SpatialInteractionSystem.hitDistance(grip, matrix: matrix, bounds: box),
                  near < depth else { continue }
            let inverse = matrix.inverse
            let origin = (inverse * Vector4(ray.origin, 1)).xyz
            let direction = (inverse * Vector4(ray.direction, 0)).xyz
            for model in mesh.mesh.models {
                for part in model.parts where part.primitiveTopology == .triangleList {
                    if mesh.materials.indices.contains(part.materialIndex),
                       let material = mesh.materials[part.materialIndex] as? PBRMaterial,
                       material.alphaMode != .opaque { continue }
                    if part.blocks(origin, direction, before: depth) {
                        return true
                    }
                }
            }
        }
        return false
    }
}

private extension Mesh.Part {
    func blocks(_ origin: Vector3, _ direction: Vector3, before depth: Float) -> Bool {
        let vertices = meshDescriptor.positions.elements
        let indices = meshDescriptor.indicies
        // Möller–Trumbore with an unnormalised local ray to keep world distance.
        for i in stride(from: 2, to: min(indexCount, indices.count), by: 3) {
            let a = Int(indices[i - 2]), b = Int(indices[i - 1]), c = Int(indices[i])
            guard a < vertices.count, b < vertices.count, c < vertices.count else { continue }
            let ab = vertices[b] - vertices[a]
            let ac = vertices[c] - vertices[a]
            let cross = direction.cross(ac)
            let det = ab.dot(cross)
            guard abs(det) > 1e-10 else { continue }
            let relative = origin - vertices[a]
            let u = relative.dot(cross) / det
            guard u >= 0, u <= 1 else { continue }
            let q = relative.cross(ab)
            let v = direction.dot(q) / det
            guard v >= 0, u + v <= 1 else { continue }
            let distance = ac.dot(q) / det
            if distance > 0 && distance < depth - 0.00001 {
                return true
            }
        }
        return false
    }
}

private extension SpatialSurface {
    func point(_ uv: Vector2) -> Point {
        Point(x: uv.x * size.width, y: uv.y * size.height)
    }
}
