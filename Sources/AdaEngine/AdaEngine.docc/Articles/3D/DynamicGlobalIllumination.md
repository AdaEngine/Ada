# Dynamic global illumination

Let runtime geometry hide the sky and the sun, and let light bounce between surfaces, without a bake and
without ray tracing hardware.

## Overview

Without dynamic global illumination, every surface receives the full environment light: the inside of a
closed room is as bright as an open field unless you bake lightmaps or place probes. SOLYARA is AdaEngine's
dynamic global illumination system. Select `.dynamic` to use it. SOLYARA works from distance fields of the
scene geometry at runtime:

- it traces the sky visibility of each visible surface and attenuates the environment's diffuse light and
  the flat ambient light;
- it blocks the light of the directional lights, including the default sun, where geometry stands between the
  surface and the light, even when the light casts no shadow maps;
- it keeps a surface cache with the colour, the emission and the light of the surfaces around the camera, so
  that light from the sun, from point and spot lights and from emissive materials bounces to neighbouring
  surfaces, and a coloured wall tints what is next to it;
- it gathers the sky and the bounced light that reach the visible surfaces with screen probes, and lights each
  pixel with its own normal, so normal maps and curved surfaces show in the indirect light;
- it dims the environment's reflection on surfaces that the scene hides from the sky.

Reflections of the scene itself are not part of it yet. Lightmaps, baked irradiance probes and emission seen
directly behave as before.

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

### Add contact occlusion

The method gathers light from one probe per 16x16 pixels, so it does not resolve contact shadows smaller than a
tile, such as the line where a ball touches the floor. Screen-space ambient occlusion adds them. It is off by
default for every camera; turn it on next to the method, preferably with CORTAO:

```swift
var environment = Environment3D()
environment.globalIllumination = .dynamic
environment.ambientOcclusion = ScreenSpaceAO3D(isEnabled: true, technique: .cortao)
camera.components += environment
```

The occlusion darkens only the indirect light, which includes the light of the method, never the sun or other
direct lights. CORTAO accumulates its result over frames. As the camera turns, it blends nearby history samples that match the
surface depth. When dynamic GI is active, CORTAO applies scalar occlusion to the indirect light already
computed by the main pass. This preserves the sky visibility of enclosed rooms. With ordinary image-based
lighting, the composite can use bent normals for its environment lookup. See `ScreenSpaceAO3D` for its radius,
intensity and sample count.

## Sun, lights and emitters

Directional lights, including the default sun of a scene without lights, no longer reach surfaces that the
scene geometry hides from them: the primary one and the up to three further ones that the image draws. Where
a light casts shadow maps and one of its cascades covers a surface, the shadow map alone decides, so its sharp
shadow keeps no soft fringe. Beyond the last cascade, and for lights without shadow maps, the field decides;
across the last cascade's blend band the two are mixed, so no seam shows where the cascades end. Surfaces of a
mesh with `receiveShadows` turned off receive neither. Point and spot lights keep their own shadows in the image, if any; in the surface
cache every light is blocked by the field.

The light that reaches a surface is stored in the surface cache and sent on to the surfaces around it. A
sun patch on the floor lights the walls and the ceiling, a red wall tints a white wall beside it, and a mesh
with an emissive material lights its surroundings. The cache takes the colour from the base colour factor
and a small copy of the base colour texture of each material, and the emission from the emissive colour,
strength and the average colour of the emissive texture.

Bounced light builds up over several frames: each frame refreshes up to 128 bricks of 8x8x8 cached voxels,
nearest and most recently changed first. Light that newly reaches a surface shows at once; light that leaves
it fades over several refreshes of its brick. When a point or spot light moves, changes or turns off, or geometry
moves, the bricks it reaches are refreshed before the others and let go of their old light faster, so the light
follows within a few dozen frames even when the cache holds far more bricks than one frame refreshes, also while
the sun turns. A change of a directional light reaches every brick, so it only speeds up the refreshes in their usual
order. A moving point or spot light speeds up a brick for four refreshes at most once every 16 frames, and a turning
sun speeds up four of every 16 refreshes of a brick, so that a light that keeps changing does not keep the bounced
light noisy.
Light keeps bouncing as long as it is stored, so a room of very bright surfaces takes longer to darken after
its light is turned off than a room of darker ones.

Up to four directional lights and eight point or spot lights per camera light the cache. Further lights still
light surfaces directly but do not bounce; the status reports how many were left out and why.

While the method runs, it replaces screen-space global illumination and dynamically relit irradiance probes on
the same camera, because they would add the same bounced light a second time. Baked lightmaps and baked
probes are not affected.

The complete example at the end of this article builds a room with a coloured wall and a sun patch.

## How the image gathers light

The image does not trace every pixel. It places screen probes on the visible surfaces: one probe for each tile of
16x16 rendered pixels, on the surface nearest the tile's centre, and extra probes where a tile holds more than
one surface, such as the silhouette of a column in front of a wall. A tile holds at most four extra probes, and a
frame places at most half as many extra probes as there are tiles. Each probe traces 64 rays over its hemisphere
through the scene's distance fields. A ray that meets a surface brings back the light of the surface cache,
averaged over the neighbouring cache voxels of the same surface so that the voxels do not show as patches; a ray
that leaves the field's range counts as visible sky.

Each probe keeps the light of the previous frames. It reads it from the probes nearest its position in the previous
frame that lie on the same surface, and sends its rays toward the directions that were bright, such as a sun patch
or an emitter, so that small bright sources flicker less. A probe also averages its light with the probes of the
neighbouring tiles on the same surface. The history is limited to the light that the probe's neighbourhood shows
in the current frame, so a change of the scene replaces it within a few frames; where no previous probe lies on
the same surface, as after a camera cut or where an object uncovers a surface, the probe starts again from its own
rays.

A half-resolution pass gathers the probes around each visible surface and reuses light from the previous frame
where depth and normals agree. The main pass reads nearby samples that match the surface and evaluates the light
using the fragment's shading normal. This preserves normal-map detail and keeps sky pixels from contributing at
an opaque silhouette. When no sample matches the surface, such as on a tight crease, the main pass uses the
nearest resolved sample.

The sky light that the probes gather reaches the image within a few frames of a change, such as a roof that opens.
Bounced light can be no faster than the surface cache that carries it: after a large change it builds up over the
cache's refreshes, as described above.

## Reflections

The environment's specular reflection is dimmed by the sky that the probes see around the reflection direction, so
a glossy floor in a closed room no longer reflects a bright sky. Smooth surfaces are dimmed more narrowly than rough
ones. Only the environment reflection is dimmed: the scene's own surfaces do not appear in reflections, and with the
method off the reflection is unchanged.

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

An entity that is not an occluder takes no part in the surface cache either, unless you ask for it:
`contributesLight` follows `isOccluder` until you set it, so turning `isOccluder` off later, in code or in Studio,
also takes the entity out of the cache. In the Ada Studio inspector, **Contributes light** offers
**Same as occluder**, which leaves the value unset and names the value it currently gives, **Yes** and **No**.
To let an object block light without lighting its neighbours, keep it an occluder and turn off `contributesLight`:

```swift
blackCurtain.components += GlobalIlluminationOccluder3D(isOccluder: true, contributesLight: false)
```

To let an object light its neighbours without blocking any light, such as a glowing sign that should cast no
shadow, turn off `isOccluder` and turn on `contributesLight`:

```swift
glowingSign.components += GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
```

Such an object blocks neither the sun, the other directional lights nor the sky, and the light gathered by the
surfaces behind it passes through it; the first such object a ray meets adds its own reflected and emitted light.
Since it blocks nothing, all its sides receive the sun. It sends out only the direct light it reflects and its
emission, not bounced light: the light behind it already passes through, and a bounce of its own would brighten a
closed room with every refresh. Changing either setting at runtime updates the distance field around the entity
within a few frames. The debug views show only the geometry that blocks light, so such an object is missing from
`distanceField`, `surfaceColor` and `surfaceLight`, except where it touches geometry that blocks light.

A mesh whose colour data cannot be built, or no longer fits in the shared budget described under Memory, still
blocks light but neither reflects nor emits it; the status counts it in `surfacelessMeshes`.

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
    print(status.representedMeshes, status.pendingMeshes, status.excludedMeshes, status.surfacelessMeshes, status.droppedInstances)
    print(status.memoryBytes, status.updatedBricks)
    print(status.cachedVoxels, status.bounces, status.cacheMemoryBytes, status.sunShadowed)
    print(status.contributingLights, status.leftOutLights, status.leftOutReasons, status.suppressed)
}
```

`cachedVoxels` counts the voxels of the cache bricks refreshed in the last frame, 512 per brick.
Each refresh can carry light one bounce farther by gathering light stored at other surfaces.
Different bricks refresh at different times. The `bounces` statistic counts refreshes of the nearest
occupied brick since its placement. The counter stops at 8, while SOLYARA continues to propagate light.

`sunShadowed` counts the directional lights that the field blocks. `regularProbes` is the number of tiles,
`extraProbeBudget` the most extra probes a frame may place, and `probeMemoryBytes` the probes' share of
`memoryBytes`. `excludedMeshes` counts meshes that have no
distance field, because it failed or does not fit, and `surfacelessMeshes` those that have one but no colour data. `leftOutReasons` holds
`overBudget` for lights over the limits, `outOfRange` for lights too far from the cached ranges and `disabled`
for lights without intensity. `suppressed` names the other indirect methods the camera skipped:
`screenSpaceGI` and `dynamicIrradiance`.

The probe counts of the last completed frame are read back from the GPU on request, outside the render loop:

```swift
if let counters = try await statistics?.screenProbeCounters(for: camera.id) {
    print(counters.validProbes, counters.extraProbes, counters.rejectedHistory, counters.rejectedHistoryShare)
}
```

`validProbes` counts the probes placed on a surface, `extraProbes` the extra ones among them, and
`rejectedHistory` the probes that found no history to continue.

When a camera asks for the method and it cannot run, the camera renders with ordinary lighting and
`fallbackReason` says why. For the first frames, while its compute pipelines compile in the background, the
camera also keeps ordinary lighting and the status reports `active` with nothing represented yet. To measure
GPU time, insert a `Render3DPerformanceMetrics` resource into the render world and read its
`globalIllumination` sample: the scene field, the surface cache and the half-resolution trace together.

Six debug views show what the method sees:

```swift
environment.globalIlluminationDebugView = .distanceField
environment.globalIlluminationDebugView = .skyVisibility
environment.globalIlluminationDebugView = .surfaceColor
environment.globalIlluminationDebugView = .surfaceLight
environment.globalIlluminationDebugView = .indirectLight
environment.globalIlluminationDebugView = .screenProbes
```

`distanceField` shades the surfaces that block the sky and paints the rest dark blue, so missing geometry is
visible. `skyVisibility` shows white where the whole sky reaches a surface and black where none does.
`surfaceColor` shows the colour that the surface cache holds; geometry without cache data, such as an object
with `contributesLight` off, is dark blue. `surfaceLight` shows the light stored in the cache, and
`indirectLight` the bounced light that reaches the image, both compressed so that dim and bright light show.
`screenProbes` draws each regular probe as a square and each extra probe as a diamond, filled with the light it
gathered.

## Memory

A camera that runs the method holds 64 MiB for its distance volumes, 129 MiB for the surface cache and
about 90 MiB for its screen passes and probes at 1920x1080, including 28 MiB for the probes and 40 MiB for
resolved light and surface history. The screen
part grows with the number of pixels. All cameras share up to
64 MiB of mesh field data and 16 MiB of surface colour data, which the CPU also keeps in system memory.
The memory is released when the method is turned off or the camera is destroyed, and the screen resources
are recreated when the camera is resized.

## Performance

On an NVIDIA RTX 4070 at 1920x1080 in a release build, the method added 3.25 ms of median GPU time and held
about 286 MiB for one view. The benchmark scene contains 400 spheres, 16 moving boxes, a moving camera, a sun
and eight point and spot lights. The `globalIllumination` sample took 2.23 ms and covers the surface cache,
screen probes and half-resolution trace of the sun. The geometry pass includes the shading that reads them.

Distance fields of new meshes are built on a background thread. Until a field is ready, its mesh does
not block the sky.

## Platforms

| Platform | State |
| --- | --- |
| Windows (Vulkan) | Supported and verified |
| Linux (Vulkan), macOS (Metal) | Enabled, not yet verified on hardware |
| Web, iOS, visionOS, Android | Not supported; ordinary lighting with a reported reason |

The method needs compute passes and linear filtering of 32-bit float textures, which desktop GPUs
provide. A device without them, and a camera with a rasterization rate map, keep ordinary lighting. So does a
camera whose compute passes the device failed to create; `fallbackReason` then quotes the device's message, and
screen-space GI and dynamic probes keep running for that camera.

## Limitations

- Sky light and bounced light come from one probe per 16x16 pixels and the extra probes at silhouettes, so
  detail smaller than a tile, such as the contact of a ball with the floor, is smeared: the floor around a ball
  is darkened a little beyond its contact. Sharp contact occlusion is not the goal: combine the method with
  screen-space ambient occlusion for small details, as described in "Add contact occlusion" above.
- A still camera keeps its indirect light within about 2% from frame to frame. With temporal upscaling the
  probes move with the jittered image, and a few pixels where the light changes steeply can vary slightly more.
- Moving the camera or objects updates a limited part of the representation each frame. After a jump of the
  camera across the scene, surfaces far from the new position can be lit with stale data for about half a
  second while the nearest parts are refreshed first.
- A ray that needs more than 48 steps, which happens among many small objects, is treated as reaching the sky.
- The surface cache stores one colour per voxel, so detail smaller than a voxel of the range, and the pattern of
  an emissive texture, are averaged. Each mesh's colour data has at most 32 voxels along its longest side.
- Bounced light and the sun's field visibility come from the same thickened field as the sky visibility, so
  openings narrower than about two voxels can let no sun through, and light can leak through walls thinner than
  the voxel of their mesh.
- The field visibility of directional lights is traced at half resolution from a start that moves within a voxel, averaged over
  a few frames and over 8x8 full-resolution pixels, so its edges are soft and reach about a voxel beyond the
  object, and the shadow of a moving object trails it by a few frames. This shows only beyond the shadow maps'
  last cascade and for lights without shadow maps.
- Bounced light in the surface cache settles over several refreshes, so that its noise averages out; the faster
  refreshes after a change of light make it slightly noisier for a moment, and while the sun keeps turning a quarter
  of the refreshes of each brick are faster ones, so it stays slightly noisier. Direct light and emission that reach a
  cached surface show at once. Each frame refreshes 128
  bricks. The region a changed light reaches comes first, but a light that reaches most of a large cache, such
  as a sun that turns, still takes several frames to reach all of it, and a closed room of nearly white surfaces
  keeps its bounced light for a long time.
- Bounced light is added to diffuse light only. Glossy reflections of lit surfaces are not part of this method;
  only the environment's reflection is dimmed where the sky is hidden.
- The scene is gathered every frame for every camera that uses the method. Placements far beyond the range cost
  little, and a frame in which nothing near the camera changed reuses the previous result, but each static instance
  is still visited: 100,000 instances far away cost about 0.4 ms of CPU time per frame on a desktop CPU. Only the
  nearest 16,384 placements are represented in the field.

## Complete example

Use this file as the source of an executable target that depends on `AdaEngine`. It prints
`active dynamic`, the number of pending meshes, which falls to zero as the fields are built, and the number of
cached voxels and lights. The sun shines through the skylight onto the floor without shadow maps; the patch
lights the room, and the red wall tints the floor and the walls next to it.

```swift
import AdaEngine

/// A closed room with a skylight: the sky lights what the opening can see and fades toward the corners, the sun
/// leaves a patch on the floor that lights the room, and a red wall tints its neighbours.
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
        func material(_ colour: Vector4) -> PBRMaterial {
            let material = PBRMaterial()
            material.baseColorFactor = colour
            material.metallicFactor = 0
            material.roughnessFactor = 1
            return material
        }
        let white = material([0.8, 0.8, 0.8, 1])
        let red = material([0.8, 0.1, 0.1, 1])

        // The interior spans 4 x 3 x 4 metres. The two ceiling slabs leave a skylight of 2 metres.
        let walls: [(name: String, size: Vector3, position: Vector3, material: PBRMaterial)] = [
            ("Floor", [4.6, 0.3, 4.6], [0, -1.65, 0], white),
            ("Ceiling, near", [4.6, 0.3, 1.3], [0, 1.65, -1.65], white),
            ("Ceiling, far", [4.6, 0.3, 1.3], [0, 1.65, 1.65], white),
            ("Far wall", [4.6, 3.6, 0.3], [0, 0, 2.15], white),
            ("Left wall", [0.3, 3.6, 4.6], [2.15, 0, 0], red),
            ("Right wall", [0.3, 3.6, 4.6], [-2.15, 0, 0], white),
            ("Near wall", [4.6, 3.6, 0.3], [0, 0, -2.15], white)
        ]
        for wall in walls {
            app.main.spawn(wall.name) {
                Mesh3DComponent(mesh: Mesh.generateCube(size: wall.size, renderDevice: device), materials: [wall.material])
                Transform(position: wall.position)
            }
        }

        // A steep sun without shadow maps: the scene field alone keeps it out of the room except through the skylight.
        app.main.spawn("Sun") {
            DirectionalLightComponent(intensity: 3, castShadows: false)
            Transform(rotation: Quat.euler([0.3, 1.3, 0]))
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
            + "\(status.cachedVoxels) cached voxels, \(status.contributingLights) lights, "
            + "\(status.memoryBytes / (1024 * 1024)) MiB" + (status.fallbackReason.map { ", \($0)" } ?? "")
        if text != report.text {
            report.text = text
            print(text)
        }
    }
}
```
