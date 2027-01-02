import AdaEngine
#if os(WASI)
import AdaWebXR
#else
import AdaOpenXR
#endif

#if os(Android)
@_cdecl("ada_android_start")
public func startAndroidApp() {
    AndroidRuntime.startImmersive { try await ThrowRoom.play() }
}
#elseif os(WASI)
@main
struct WebXRRoom {
    @MainActor
    static func main() {
        WebXRBrowser.launch { try await ThrowRoom.play() }
    }
}
#else
@main
struct OpenXRRoom {
    @MainActor
    static func main() async {
        do {
            try await ThrowRoom.play()
        } catch {
            FileHandle.standardError.write(Data("OpenXRRoom: \(error)\n".utf8))
            exit(1)
        }
    }
}
#endif

@MainActor
private final class ThrowRoom {
    #if os(WASI)
    private let host = WebXRHost()
    #else
    private let host = OpenXRHost()
    #endif
    private let trackedHands = RoomHands()
    private var cubes: [Entity] = []
    private var markers: [Entity] = []
    private var indicators: [Entity] = []
    private var velocities = [Vector3](repeating: .zero, count: 3)
    private var held: Entity.ID?
    private var owner: Int?
    private var resetHeld = false
    private var resetRequested = false
    private var panelAnchor: Entity?
    private var center = Vector3.zero
    private var floorParts: [Entity] = []
    private var floorY: Float = 0

    static func play() async throws {
        let room = ThrowRoom()
        room.host.onInputLost = { [weak room] in
            guard let room else {
                return
            }
            room.trackedHands.hide()
            let hidden = Transform(position: [0, -100, 0])
            for marker in room.markers + room.indicators {
                marker.components[Transform.self] = hidden
                marker.components[GlobalTransform.self] = GlobalTransform(matrix: hidden.matrix)
            }
        }
        room.host.spatialView = SpatialView { [weak room] content in
            room?.panelAnchor = content.world.spawn("Reset panel") { Transform() }
        } attachments: { [weak room] in
            if let anchor = room?.panelAnchor {
                Attachment(id: "reset") {
                    Button(action: { [weak room] in room?.resetRequested = true }) {
                        Text("Reset cubes")
                            .font(.system(size: 24))
                            .foregroundColor(.white)
                            .frame(width: 176, height: 68)
                            .background(Color.fromHex(0x103B44))
                            .border(Color.fromHex(0xFFDC94), lineWidth: 4)
                    }
                }
                .frame(width: 0.18, height: 0.08)
                .position(x: -0.22, y: -0.08, z: 0.52)
                .billboard(.camera)
                .parent(anchor)
            }
        }.onFrame { [weak room] content, _ in
            guard let room, room.cubes.isEmpty, let head = content.world.getResource(SpatialTrackingFrame.self)?.head else {
                return
            }
            room.panelAnchor?.components[Transform.self] = Transform(position: head.origin)
        }
        try await room.host.run { world in
            world.spawn("Afternoon sun") {
                DirectionalLightComponent(
                    radiance: [1, 0.85, 0.65],
                    intensity: 3.9,
                    castShadows: true,
                    shadowDistance: 5,
                    shadowBias: 0.0015,
                    shadowSlopeBias: 0.004
                )
                Transform(rotation: Quat.euler([0.75, 0.55, 0]))
            }
        } update: { world, input in
            room.tick(world, input)
        }
    }

    private func build(_ world: World, _ input: OpenXRInput) {
        guard let device = RenderEngine.shared?.renderDevice else {
            return
        }
        center = input.head.origin
        let colors: [Vector3] = [[0.008, 0.44, 0.52], [1, 0.28, 0.018], [0.34, 0.09, 0.68]]
        let teal: Vector3 = [0.015, 0.095, 0.115]
        let maple: Vector3 = [0.63, 0.36, 0.19]
        let ivory: Vector3 = [0.96, 0.85, 0.64]
        let coral: Vector3 = [0.94, 0.082, 0.047]
        @discardableResult
        func box(_ size: Vector3, _ offset: Vector3, _ color: Vector3, glow: Float = 0.34, castsShadow: Bool = true) -> Entity {
            let material = PBRMaterial()
            material.baseColorFactor = Vector4(color, 1)
            material.metallicFactor = 0
            material.roughnessFactor = 0.7
            material.emissiveFactor = color
            material.emissiveStrength = glow
            return world.spawn {
                Mesh3DComponent(
                    mesh: Mesh.generateCube(size: size, renderDevice: device),
                    materials: [material],
                    castShadows: castsShadow,
                    receiveShadows: true
                )
                Transform(position: center + offset)
            }
        }
        floorY = input.floorY
        let floor = input.floorBased ? floorY - center.y : -1.6
        floorParts.append(box([6, 0.08, 7], [0, floor - 0.04, 1], [0.43, 0.28, 0.18]))
        box([6, 4, 0.1], [0, 0, 3.2], [0.115, 0.34, 0.36])
        box([6, 1.4, 0.02], [0, -1.32, 3.14], teal)
        box([6, 0.055, 0.04], [0, -0.62, 3.12], maple)
        for x: Float in [-3, 3] {
            box([0.1, 4, 7], [x, 0, 1], [0.72, 0.64, 0.46], castsShadow: false)
        }
        // Let sunlight pass through the skylight and side panels between the timber beams.
        box([6, 0.08, 7], [0, 2.03, 1], [0.52, 0.8, 1], glow: 1.15, castsShadow: false)
        for x: Float in [-2.85, -0.85, 1.35, 2.85] {
            box([0.09, 0.1, 5.6], [x, 1.91, 0.3], maple)
        }
        box([1.52, 1.52, 0.11], [0, -0.12, 3.08], teal)
        for sign: Float in [-1, 1] {
            box([0.11, 4, 0.16], [sign * 1.35, 0, 3.08], maple)
            box([0.026, 2.2, 0.018], [sign * 1.35, 0, 2.99], ivory)
            floorParts.append(box([0.04, 0.03, 5], [sign * 1.35, floor, 0.5], ivory, glow: 0.6))
            box([0.35, 0.025, 0.02], [sign * 0.94, -0.12, 3.1], ivory)
        }
        for i in 0..<3 {
            let edge = 1.1 - Float(i) * 0.36
            box([edge, edge, 0.05], [0, -0.12, 3 - Float(i) * 0.055], i == 1 ? ivory : coral)
            let cube = box([0.105, 0.105, 0.105], start(i), colors[i], glow: 0.2)
            cube.components += SpatialGrabbable(halfExtents: [0.0525, 0.0525, 0.0525])
            cubes.append(cube)
        }
        box([0.95, 0.06, 0.41], [0, -0.4025, 0.44], maple)
        box([0.95, 0.008, 0.018], [0, -0.372, 0.635], ivory)
        box([0.95, 0.025, 0.01], [0, -0.405, 0.233], teal)
        for i in 0..<2 {
            markers.append(box([0.045, 0.045, 0.1], .zero, colors[i]))
            indicators.append(box([0.015, 0.015, 0.015], .zero, [1, 0.94, 0.5]))
        }
    }

    private func start(_ i: Int) -> Vector3 { [Float(i - 1) * 0.23, -0.32, 0.44] }

    private func tick(_ world: World, _ input: OpenXRInput) {
        if cubes.isEmpty { build(world, input) }
        guard !cubes.isEmpty else {
            return
        }
        if input.floorY != floorY {
            for part in floorParts {
                guard var transform = part.components[Transform.self] else { continue }
                transform.position.y += input.floorY - floorY
                part.components[Transform.self] = transform
            }
            floorY = input.floorY
        }
        let hands = [input.left, input.right]
        for (i, hand) in hands.enumerated() {
            let hidden = Transform(position: [0, -100, 0])
            // Keep the opaque controller model behind its aim ray, even when both poses coincide.
            markers[i].components[Transform.self] = hand.grip.map { pose in
                var marker = pose
                marker.origin -= (hand.aim ?? pose).z.xyz * 0.06
                return Transform(matrix: marker)
            } ?? hidden
            let stick = hand.stick ?? .zero
            let offset = Vector3(stick.x * 0.03, hand.secondary == true ? 0.09 : 0.045, stick.y * 0.03)
            let scale: Float = hand.click == true ? 3 : 1 + (hand.trigger ?? 0)
            indicators[i].components[Transform.self] = hand.grip.map {
                Transform(scale: Vector3.one * scale, position: $0.origin + offset)
            } ?? hidden
        }
        let selection = world.getResource(SpatialSelection.self)
        let sources = [input.leftInteractor, input.rightInteractor]
        let handReset = trackedHands.update(world, input: input, center: center, selection: selection)
        let reset = hands.contains { $0.primary == true } || handReset
        defer {
            resetHeld = reset
            resetRequested = false
        }
        let current = selection?.isGrabbed == true ? selection?.entityID : nil
        if input.reset { held = nil; owner = nil }
        if let current, let first = selection?.interactors.first {
            owner = first == .leftHand ? 0 : 1
            #if !os(WASI)
            if current != held { host.pulse(first == .leftHand ? .left : .right) }
            #endif
        }
        for (i, cube) in cubes.enumerated() {
            guard var pose = cube.components[Transform.self] else { continue }
            if current == cube.id {
                velocities[i] = .zero
                continue
            }
            if held == cube.id, let owner {
                velocities[i] = sources[owner].releaseVelocity ?? .zero
            }
            if resetRequested || (reset && !resetHeld) {
                pose = Transform(position: center + start(i))
                velocities[i] = .zero
            } else {
                velocities[i].y -= 9.81 * input.delta
                pose.position += velocities[i] * input.delta
                let p = pose.position - center
                let onTable = abs(p.x) < 0.475 && abs(p.z - 0.44) < 0.205 && p.y > -0.42
                let floor: Float = input.floorBased ? floorY + 0.0525 : center.y - 1.5475
                let bottom = onTable ? center.y - 0.32 : floor
                if pose.position.y < bottom {
                    pose.position.y = bottom
                    velocities[i] = .zero
                }
                if p.z > 2.8 {
                    pose.position.z = center.z + 2.8
                    velocities[i].z *= -0.35
                }
            }
            cube.components[Transform.self] = pose
        }
        held = current
    }
}
