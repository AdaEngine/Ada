import AdaEngine

@MainActor
final class Foundry {
    private var camera: Entity?
    private var rotor: Entity?
    private var core: Entity?

    private func orientation(yaw: Float, pitch: Float) -> Quat {
        let cy = Math.cos(yaw * 0.5)
        let sy = Math.sin(yaw * 0.5)
        let cp = Math.cos(pitch * 0.5)
        let sp = Math.sin(pitch * 0.5)
        return Quat(x: cy * sp, y: sy * cp, z: -sy * sp, w: cy * cp)
    }

    private func populate(_ world: World, device: any RenderDevice) {
        var view = Camera()
        view.backgroundColor = Color(0.008, 0.013, 0.032, 1)
        var environment = Environment3D()
        environment.shadows.isEnabled = true
        environment.shadowCascadeCount = 1
        environment.shadows.resolution = 1024
        environment.antiAliasing = .fxaa
        environment.screenSpaceReflection.isEnabled = false
        environment.ambientOcclusion.isEnabled = false
        camera = world.spawn("Orbit", bundle: Camera3D(
            camera: view,
            perspectiveProjection: PerspectiveProjection(near: 0.1, far: 80, fieldOfView: .degrees(45)),
            environment: environment
        ))
        world.spawn("Sun") {
            DirectionalLightComponent(radiance: [1, 0.83, 0.64], intensity: 5.2, castShadows: true, shadowDistance: 27)
            Transform(rotation: orientation(yaw: 0.86, pitch: 0.75))
        }
        world.spawn("Blue rim") {
            DirectionalLightComponent(radiance: [0.26, 0.57, 1], intensity: 2.8, castShadows: false)
            Transform(rotation: orientation(yaw: -2.35, pitch: 0.38))
        }
        world.spawn("Crucible light") {
            PointLightComponent(radiance: [1, 0.22, 0.025], intensity: 42, castShadows: false, range: 7)
            Transform(position: [0, 1.2, 0])
        }

        let cube = Mesh.generateCube(size: .one, renderDevice: device)
        let steel = PBRMaterial()
        steel.metallicFactor = 0.56
        steel.roughnessFactor = 0.31
        rotor = world.spawn("Turbine blades") {
            Mesh3DInstancesComponent(mesh: cube, materials: [steel], instances: [])
            Transform()
        }
        let base = PBRMaterial()
        base.baseColorFactor = [0.013, 0.022, 0.047, 1]
        base.roughnessFactor = 0.62
        base.metallicFactor = 0.13
        world.spawn("Shadow deck") {
            Mesh3DComponent(mesh: cube, materials: [base], castShadows: false, receiveShadows: true)
            Transform(scale: [65, 0.16, 65], position: [0, -1.32, 0])
        }
        let plasma = PBRMaterial()
        plasma.baseColorFactor = [1, 0.35, 0.025, 1]
        plasma.emissiveFactor = [1, 0.22, 0.018]
        plasma.emissiveStrength = 2.6
        let sphere = Mesh.generateSphere(radius: 0.86, renderDevice: device)
        core = world.spawn("Molten core") {
            Mesh3DComponent(mesh: sphere, materials: [plasma])
            Transform()
        }
    }

    func update(world: World, frame: DemoFrame) {
        if camera == nil {
            guard let renderer = unsafe RenderEngine.shared else {
                return
            }
            populate(world, device: renderer.renderDevice)
        }
        let t = frame.time
        let yaw = 0.36 + t * 0.12 + frame.cursor.x * 1.7
        let pitch = 0.70 + frame.cursor.y * 0.43
        let viewport = camera?.components[Camera.self]?.logicalViewport.rect.size.asVector2 ?? frame.size
        let aspect = viewport.x > 0 && viewport.y > 0 ? viewport.x / viewport.y : 1
        let distance = max(14.8, 16 / aspect)
        let radius = distance * Math.cos(pitch)
        camera?.components[Transform.self] = Transform(
            rotation: orientation(yaw: yaw, pitch: pitch),
            position: [-radius * Math.sin(yaw), distance * Math.sin(pitch) - 0.55, -radius * Math.cos(yaw)]
        )
        core?.components[Transform.self] = Transform(position: [0, 0.65 + 0.25 * Math.sin(t * 2.4), 0])
        let density = frame.stress ? 2 : 1
        let slices = 128 * density
        let bands = 8 * density
        let palette: [Vector4] = [
            [0.95, 0.18, 0.025, 1], [0.70, 0.81, 0.89, 1], [0.18, 0.32, 0.45, 1],
            [0.05, 0.53, 0.64, 1], [0.045, 0.145, 0.25, 1], [0.96, 0.41, 0.08, 1],
            [0.43, 0.61, 0.72, 1], [0.06, 0.27, 0.39, 1]
        ]
        let spacing = 2 * Float.pi / Float(slices)
        var instances: [Mesh3DInstance] = []
        instances.reserveCapacity(slices * bands)
        for band in 0..<bands {
            let k = Float(band) / Float(density)
            let r = 1.65 + k * 0.56
            let spin = t * (band.isMultiple(of: 2) ? 0.22 : -0.17) + k * 0.08
            let color = palette[band / density]
            let thin = 0.475 / Float(density)
            for slice in 0..<slices {
                let angle = Float(slice) * spacing + spin
                let swell = Math.sin(angle * 4 - 1.52 * t + k * 0.95)
                let impact = max(0, 1 - abs(angle - spin - frame.wave * 3.65) * 2.2)
                let h = 0.46 + 0.26 * swell + impact * 1.2
                let elevation = 0.24 * Math.sin(2 * angle + k - t) + 0.65 * swell + 1.3 * impact
                let position = Vector3(Math.sin(angle) * r, elevation, Math.cos(angle) * r)
                let matrix = Transform3D(
                    translation: position,
                    rotation: orientation(yaw: angle, pitch: 0.42 * swell),
                    scale: [spacing * r * 0.78, h, thin]
                )
                let highlight = slice.isMultiple(of: 16 * density)
                instances.append(Mesh3DInstance(
                    id: UInt64(instances.count + 1),
                    transform: matrix,
                    color: highlight ? [1, 0.76, 0.28, 1] : color
                ))
            }
        }
        rotor?.components[Mesh3DInstancesComponent.self]?.instances = instances
        #if os(WASI)
        recordWorkload(count: instances.count, time: t)
        #endif
    }
}
