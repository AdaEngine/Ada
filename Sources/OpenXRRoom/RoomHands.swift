import AdaEngine
#if os(WASI)
import AdaWebXR
#else
import AdaOpenXR
#endif

/// The room creates this geometry only when a real hand sample is available.
@MainActor
final class RoomHands {
    private let hidden = Transform(position: [0, -100, 0])
    private var markers: [[Entity]] = []
    private var dots: [Entity] = []
    private var button: [Entity] = []
    private var aimTime = [Float](repeating: 0, count: 2)
    private var wasPinching = [false, false]

    func hide() {
        let global = GlobalTransform(matrix: hidden.matrix)
        for row in markers {
            for marker in row {
                marker.components[Transform.self] = hidden
                marker.components[GlobalTransform.self] = global
            }
        }
        for entity in dots + button {
            entity.components[Transform.self] = hidden
            entity.components[GlobalTransform.self] = global
        }
        aimTime = [0, 0]
        wasPinching = [false, false]
    }

    private func prepare(_ world: World) {
        guard let device = RenderEngine.shared?.renderDevice else {
            return
        }
        let bead = Mesh.generateSphere(radius: 1, segments: 8, rings: 6, renderDevice: device)
        let cube = Mesh.generateCube(renderDevice: device)
        func material(_ color: Vector3) -> PBRMaterial {
            let item = PBRMaterial()
            item.baseColorFactor = Vector4(color, 1)
            item.metallicFactor = 0
            item.emissiveFactor = color * 0.8
            return item
        }
        func marker(_ mesh: Mesh, _ surface: PBRMaterial) -> Entity {
            world.spawn {
                Mesh3DComponent(mesh: mesh, materials: [surface])
                Transform(position: [0, -100, 0])
            }
        }
        // The finger guides must not occlude the surface they are touching.
        func guide(_ color: Vector3) -> PBRMaterial {
            let item = material(color)
            item.baseColorFactor = Vector4(color, 0.85)
            item.alphaMode = .blend
            return item
        }
        let white = guide([1, 0.96, 0.7])
        let colors: [Vector3] = [[0.05, 0.8, 1], [1, 0.48, 0.09], [0.6, 0.17, 0.82]]
        for i in 0..<2 {
            let tint = guide(colors[i])
            markers.append(OpenXRJoint.allCases.map { joint in
                marker(bead, joint == .indexTip || joint == .thumbTip ? white : tint)
            })
            dots.append(marker(bead, white))
        }
        button = [marker(cube, material([0.025, 0.06, 0.1]))]
        for color in colors { button.append(marker(cube, material(color))) }
    }

    /// Keep a short aim grace period because pinching bends the pointing finger.
    func update(_ world: World, input: OpenXRInput, center: Vector3, selection: SpatialSelection?) -> Bool {
        let sources = [input.leftInteractor, input.rightInteractor]
        let active = sources.contains { $0.hand != nil }
        if active && markers.isEmpty { prepare(world) }
        guard !markers.isEmpty else {
            return false
        }
        guard active else {
            hide()
            return false
        }
        let target = center + Vector3(0.35, -0.02, 0.8)
        var reset = false
        for (i, source) in sources.enumerated() {
            dots[i].components[Transform.self] = hidden
            guard let hand = source.hand else {
                for entity in markers[i] { entity.components[Transform.self] = hidden }
                aimTime[i] = 0
                wasPinching[i] = false
                continue
            }
            for joint in OpenXRJoint.allCases {
                let entity = markers[i][joint.rawValue]
                guard let sample = hand[joint] else {
                    entity.components[Transform.self] = hidden
                    continue
                }
                let radius = min(0.016, max(0.005, sample.radius ?? 0.008))
                entity.components[Transform.self] = Transform(scale: .one * radius, position: sample.pose.origin)
            }
            let busy = selection?.interactors.contains(hand.palm.interactor) == true
            aimTime[i] = busy || hand.pinchStrength == nil ? 0 : max(0, aimTime[i] - input.delta)
            if hand.isPointing, !busy, let tip = hand[.indexTip]?.pose.origin, let base = hand[.indexProximal]?.pose.origin {
                let vector = tip - base
                if vector.length > 0.01 {
                    let ray = Ray(origin: tip, direction: vector.normalized)
                    let distance = ray.direction.z > 0.01 ? (target.z - tip.z) / ray.direction.z : -1
                    let point = ray.point(in: distance)
                    if distance > 0 && (point - target).length < 0.115 { aimTime[i] = 0.45 }
                    let dot = aimTime[i] > 0 ? target + Vector3(0, 0, -0.04) : ray.point(in: 0.08)
                    dots[i].components[Transform.self] = Transform(scale: .one * 0.009, position: dot)
                }
            }
            if source.grab == .pinch && !wasPinching[i] && !busy, let grip = source.grip,
               aimTime[i] > 0 || (grip.origin - target).length < 0.1 {
                reset = true
                aimTime[i] = 0
            }
            wasPinching[i] = hand.isPinching
        }
        let scale: Float = aimTime.contains { $0 > 0 } ? 1.25 : 1
        button[0].components[Transform.self] = Transform(scale: Vector3(0.18, 0.085, 0.015) * scale, position: target)
        for i in 0..<3 {
            let offset = Vector3(Float(i - 1) * 0.05, 0, -0.013) * scale
            button[i + 1].components[Transform.self] = Transform(scale: Vector3(0.035, 0.035, 0.01) * scale, position: target + offset)
        }
        return reset
    }
}
