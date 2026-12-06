# Dynamic global illumination

Let runtime geometry hide the sky, without a bake and without ray tracing hardware.

## Overview

Without dynamic global illumination, every surface receives the full environment light: the inside of a
closed room is as bright as an open field unless you bake lightmaps or place probes. The `dynamic` method
traces the sky visibility of each visible surface at runtime and attenuates only the environment's
diffuse light and the flat ambient light.

This is the first milestone of a larger system. It does not yet bounce light between surfaces, add light
from emissive materials, or replace reflections. Direct light, shadows, emission, lightmaps and irradiance
probes behave exactly as before.

## Turn it on

The method is off by default. Choose it for one camera:

```swift
var environment = Environment3D()
environment.globalIllumination = .dynamic
camera.components += environment
```

Or set the default for every camera that keeps `projectDefault`:

```swift
app.insertResource(GlobalIlluminationProjectDefault3D(method: .dynamic))
```

A camera's own value wins over the project default, and `off` always turns it off. While path tracing is
enabled for a camera, path tracing owns its lighting. The scene file stores the camera's choice in the
`globalIllumination` key of `Environment3D`. Ada Studio keeps the value but has no inspector control yet.

## Light the scene so that you can see it

Direct light is not part of this method. In particular, a scene without any light gets a default sun that
casts no shadows and therefore lights the inside of a closed room. Add your own directional light with
shadows, or one with zero intensity to light the scene with the sky only:

```swift
app.main.spawn("No sun") {
    DirectionalLightComponent(intensity: 0, castShadows: false)
    Transform()
}
```

Because light does not yet bounce, a room that sees only a small part of the sky is much darker than in
reality.

The complete example at the end of this article builds such a room.

## What blocks the sky

Opaque and alpha-tested static meshes block the sky, including imported meshes and meshes that you create or
combine at runtime. Each distinct geometry gets a distance field that is built in the background, cached
between runs and shared by all its instances. A view keeps rendering while fields are pending.

The following surfaces receive the attenuated light but do not block it:

- skinned and morphed meshes;
- terrain;
- meshes with more than 1,000,000 triangles.

Blended surfaces neither block the sky nor receive the attenuation.

Remove an entity and its descendants from occlusion with `GlobalIlluminationOccluder3D`:

```swift
glassRoof.components += GlobalIlluminationOccluder3D(isOccluder: false)
```

Alpha-tested materials block the sky as if they were solid. Foliage, fences and grilles can darken what is
behind them too much until you opt them out.

## Range and resolution

The scene representation follows the camera in four nested ranges:

| Level | Width of the range | Voxel | A thin wall appears |
| --- | --- | --- | --- |
| 0 | 12.8 m | 0.1 m | 0.1 to 0.2 m thick |
| 1 | 25.6 m | 0.2 m | 0.2 to 0.4 m thick |
| 2 | 51.2 m | 0.4 m | 0.4 to 0.8 m thick |
| 3 | 102.4 m | 0.8 m | 0.8 to 1.6 m thick |

Walls thinner than a voxel still block the sky because they are thickened. For the same reason, openings
narrower than about two voxels, such as slits and small windows, can close, and the detail of the
occlusion decreases with distance from the camera. Outside the last range the sky is fully visible.

Each mesh also has its own resolution. Its distance field has at most 64 voxels along its longest side, so
the voxel of a mesh is its longest side divided by 64: about 0.5 m for a 30 m building. Walls much thinner
than the voxel of their mesh can let sky light leak through. Split such a building into several meshes, or
keep walls at least as thick as that voxel.

## Check what runs

`Render3DGlobalIlluminationStatistics` is a resource of the render world. Its snapshots are keyed by the
camera's entity identifier:

```swift
let statistics = app.getSubworldBuilder(by: .renderWorld)?.getResource(Render3DGlobalIlluminationStatistics.self)
if let status = statistics?.snapshots["\(camera.id)"] {
    print(status.active, status.fallbackReason ?? "")
    print(status.representedMeshes, status.pendingMeshes, status.excludedMeshes, status.droppedInstances)
    print(status.memoryBytes, status.updatedBricks)
}
```

When a camera asks for the method and it cannot run, the camera renders with ordinary lighting and
`fallbackReason` says why. To measure GPU time, insert a `Render3DPerformanceMetrics` resource into the
render world and read its `globalIllumination` sample.

Two debug views show what the method sees:

```swift
environment.globalIlluminationDebugView = .distanceField
environment.globalIlluminationDebugView = .skyVisibility
```

`distanceField` shades the surfaces that block the sky and paints the rest dark blue, so missing geometry is
visible. `skyVisibility` shows white where the whole sky reaches a surface and black where none does.

## Memory

A camera that runs the method holds 32 MiB for its distance volumes and 36 bytes for each half-resolution
pixel of its screen passes, about 18 MiB at 1920x1080. All cameras share up to 64 MiB of mesh field data, which the CPU also keeps in system memory.
The memory is released when the method is turned off or the camera is destroyed, and the screen resources
are recreated when the camera is resized.

## Performance

On an NVIDIA RTX 4070 at 1920x1080 in a release build, the method added 1.6 to 1.9 ms of median GPU
time in a scene of 400 spheres and 16 moving boxes with a moving camera. Most of that time is the half
resolution trace, so it grows with the number of pixels. Other GPUs and larger resolutions have not been
measured; read the `globalIllumination` sample to measure your own scene.

Distance fields of new meshes are built on a background thread. Until a field is ready, its mesh does
not block the sky.

## Platforms

| Platform | State |
| --- | --- |
| Windows (Vulkan) | Supported and verified |
| Linux (Vulkan), macOS (Metal) | Enabled, not yet verified on hardware |
| Web, iOS, visionOS, Android | Not supported; ordinary lighting with a reported reason |

The method needs compute passes and linear filtering of 32-bit float textures, which desktop GPUs
provide. A device without them, and a camera with a rasterization rate map, keep ordinary lighting.

## Limitations

- Sky visibility is estimated at half resolution from a few rays per pixel, accumulated over frames and
  smoothed over 8x8 full-resolution pixels. The estimate varies by a few percent from row to row. In a dark
  interior with tone mapping and dithering off, that and the 8-bit output can show faint bands on large flat
  surfaces, and thin bright dashes can appear where a floor meets a wall at a grazing angle. Light settles over
  several frames after large changes.
- Sharp contact occlusion is not the goal: combine the method with screen-space ambient occlusion for small
  details.
- Moving the camera or objects updates a limited part of the representation each frame. After a jump of the
  camera across the scene, surfaces far from the new position can be lit with stale data for about half a
  second while the nearest parts are refreshed first.
- A ray that needs more than 48 steps, which happens among many small objects, is treated as reaching the sky.
- The scene is gathered every frame for every camera that uses the method. A scene with hundreds of
  thousands of instances of static meshes costs noticeable CPU time per frame; only the nearest 16,384
  placements are represented in the field.

## Complete example

Use this file as the source of an executable target that depends on `AdaEngine`. It prints
`active dynamic` and the number of pending meshes, which falls to zero as the fields are built.

```swift
import AdaEngine

/// A closed room with a skylight: the sky lights what the opening can see and fades toward the corners.
/// The status of dynamic global illumination is printed whenever it changes.
@main
struct GlobalIlluminationRoomApp: App {
    var body: some AppScene {
        DefaultAppWindow()
            .addPlugins(GlobalIlluminationRoomPlugin())
            .windowMode(.windowed)
            .windowTitle("Dynamic global illumination")
    }
}

struct GlobalIlluminationRoomPlugin: Plugin {
    func setup(in app: borrowing AppWorlds) {
        let device = unsafe RenderEngine.shared.renderDevice
        let material = PBRMaterial()
        material.baseColorFactor = .one
        material.metallicFactor = 0
        material.roughnessFactor = 1

        // The interior spans 4 x 3 x 4 metres. The two ceiling slabs leave a skylight of 2 metres.
        let walls: [(name: String, size: Vector3, position: Vector3)] = [
            ("Floor", [4.6, 0.3, 4.6], [0, -1.65, 0]),
            ("Ceiling, near", [4.6, 0.3, 1.3], [0, 1.65, -1.65]),
            ("Ceiling, far", [4.6, 0.3, 1.3], [0, 1.65, 1.65]),
            ("Far wall", [4.6, 3.6, 0.3], [0, 0, 2.15]),
            ("Left wall", [0.3, 3.6, 4.6], [2.15, 0, 0]),
            ("Right wall", [0.3, 3.6, 4.6], [-2.15, 0, 0]),
            ("Near wall", [4.6, 3.6, 0.3], [0, 0, -2.15])
        ]
        for wall in walls {
            app.main.spawn(wall.name) {
                Mesh3DComponent(mesh: Mesh.generateCube(size: wall.size, renderDevice: device), materials: [material])
                Transform(position: wall.position)
            }
        }

        // A scene without lights gets a default sun without shadows, which would shine through the walls.
        app.main.spawn("No sun") {
            DirectionalLightComponent(intensity: 0, castShadows: false)
            Transform()
        }

        // A uniform sky, so that everything that darkens the room is the geometry.
        let sky = Texture2D(image: Image(width: 2, height: 1, color: Color(red: 0.8, green: 0.85, blue: 1, alpha: 1)))
        let black = Texture2D(image: Image(width: 2, height: 2, color: .black))
        var environment = Environment3D()
        environment.imageBasedLighting = .init(
            asset: AssetHandle(ImageBasedLighting3D(irradiance: sky, specular: black, brdf: black, specularLevels: 2)),
            intensity: 2
        )
        environment.globalIllumination = .dynamic
        app.main.spawn(
            "Camera",
            bundle: Camera3D(camera: Camera(), transform: Transform(position: [0, 0, -1.9]), environment: environment)
        )
    }

    func finish(for app: borrowing AppWorlds) {
        guard let statistics = app.getSubworldBuilder(by: .renderWorld)?.getResource(Render3DGlobalIlluminationStatistics.self) else {
            print("Dynamic global illumination is not available without the 3D render pipeline")
            return
        }
        app.insertResource(statistics)
        app.insertResource(GlobalIlluminationReport())
        app.addSystem(ReportGlobalIlluminationSystem.self, on: .update)
    }
}

struct GlobalIlluminationReport: Resource {
    var text = ""
}

@System
func ReportGlobalIllumination(
    _ statistics: Res<Render3DGlobalIlluminationStatistics>,
    _ report: ResMut<GlobalIlluminationReport>
) {
    for status in statistics.wrappedValue.snapshots.values {
        let text = "Global illumination: requested \(status.requested.rawValue), active \(status.active.rawValue), "
            + "meshes \(status.representedMeshes) represented and \(status.pendingMeshes) pending, "
            + "\(status.memoryBytes / (1024 * 1024)) MiB" + (status.fallbackReason.map { ", \($0)" } ?? "")
        if text != report.text {
            report.text = text
            print(text)
        }
    }
}
```
