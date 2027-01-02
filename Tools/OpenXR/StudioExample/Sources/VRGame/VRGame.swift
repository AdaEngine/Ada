import AdaEngine

#if os(Android)
import AdaOpenXR

@_cdecl("ada_android_start")
public func startGame() {
    AndroidRuntime.startImmersive {
        let host = OpenXRHost()
        try await host.run { world in
            world.spawn {
                DirectionalLightComponent(intensity: 3, castShadows: false)
                Transform(rotation: Quat.euler([-0.8, 0.6, 0]))
            }
        } update: { world, input in
            guard input.reset, let device = RenderEngine.shared?.renderDevice else { return }
            if world.getEntities().contains(where: { $0.components[SpatialGrabbable.self] != nil }) { return }
            let material = PBRMaterial()
            material.baseColorFactor = [0.08, 0.65, 0.84, 1]
            material.emissiveFactor = [0.02, 0.15, 0.2]
            world.spawn {
                Mesh3DComponent(mesh: Mesh.generateCube(size: [0.12, 0.12, 0.12], renderDevice: device), materials: [material])
                Transform(position: input.head.origin + Vector3(0, -0.15, 0.48))
                SpatialGrabbable(halfExtents: [0.06, 0.06, 0.06])
            }
        }
    }
}
#else
@main
struct VRGame {
    static func main() {
        print("Select Android in Ada Studio and enable OpenXR in Project Settings.")
    }
}
#endif
