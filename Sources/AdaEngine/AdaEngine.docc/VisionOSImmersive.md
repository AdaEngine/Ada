# visionOS Immersive Rendering

Declare the space in AdaEngine and register it in the SwiftUI app with
`AdaEngineEmbeddable`. The headset needs visionOS 26 or later and the Metal
backend. Add the AdaEngine and AdaEngineEmbeddable products. Set
`NSHandsTrackingUsageDescription` in the application target for direct pinch.
The system can provide indirect selection rays even without hand permission.
There is no raw gaze stream.

To try a portable AdaScript scene from desktop Studio on a headset, see
<doc:PlayerPreview>.

## Put a live AdaUI button beside an entity

Keep the declaration in a file importing AdaEngine. This example places a
button and a small cube in front of the tracking origin. Pinch the cube to
move it with the default SpatialGrabbable system. Press Reset to return it.
Create GPU resources in the setup closure after the renderer starts.

```swift
import AdaEngine

@MainActor
func demoSpace() -> some ImmersiveScene {
    ImmersiveSpace(id: "demo") {
        let cube = Entity(name: "Cube")
        let home = Transform(position: [0, 1.2, 1])
        return SpatialView { content in
            content.world.addEntity(cube)
            cube.components[Transform.self] = home
            cube.components[SpatialGrabbable.self] = SpatialGrabbable(
                halfExtents: [0.05, 0.05, 0.05]
            )
            let mesh = Mesh.generateCube(
                size: [0.1, 0.1, 0.1],
                renderDevice: RenderEngine.shared.renderDevice
            )
            cube.components[Mesh3DComponent.self] = Mesh3DComponent(
                mesh: mesh, materials: [PBRMaterial()]
            )
        } attachments: {
            Attachment(id: "reset") {
                Button("Reset") { cube.components[Transform.self] = home }
            }
            .frame(width: 0.14, height: 0.06)
            .position(x: 0.16, y: 1.2, z: 1)
        }
    }
    .immersionStyle(.mixed)
}
```

In the SwiftUI app file, import SwiftUI and AdaEngineEmbeddable. Register
`demoSpace().visionOSScene` beside the launcher WindowGroup. Use
`@Environment(\.openImmersiveSpace)` to call `await open(id: "demo")`.
Handle cancellation and errors in the launcher. Use
`visionOSScene(onFailure:)` to show rendering or setup errors. Reopen the
launcher and use the system dismiss action to exit. Every opening constructs a
new world. Use `onDisappear` to release game resources.

Attachment dimensions and positions are in metres, with +Y up, +Z forward
and the front facing −Z. The pivot is the centre. Use `parent(_:)` to move
with an entity, `rotation3DEffect(_:axis:)` to tilt, and `offset(z:)` for
depth. Inside each panel, ordinary view modifiers measure points. The default
density is 1,000 points per metre. Change it with `pointsPerMeter(_:)`.
Each view is a flat surface with perspective and depth. Its retained texture
is capped at 2,048 pixels per axis. Each eye samples the same content.
Mixed immersion leaves transparent regions open to passthrough. Full
immersion uses the scene background. More panels cost texture storage and
draw calls. Keep IDs unique and stable and avoid changing large view trees
on every simulation tick.

Use `UISceneView(session:)` for an authored document. Keep its
`UISceneInstance` and binding context alive across updates. A press captures
the targeted panel until release or cancellation. Indirect selection
tests opaque, indexed triangle-list meshes against the ray on press and
release. This CPU test uses the source vertices. Shader deformations,
alpha masks and blended surfaces can differ from visible depth. For game-controlled motion,
add `onSpatialDrag(target: [cube])` to SpatialView. The handler takes over
motion. Convert `event.start` and `event.location` using
`event.convert(_:relativeTo:)` and apply their difference to the initial
position. Restore that position on cancellation. Use `onFrame` for one
simulation tick per stereo frame. The update closure observes model changes.

Check world tracking if the space fails to open. Only the simulator can use
a fixed viewer when tracking is unsupported. Test reach, permissions,
tracking loss, alignment and mixed-mode coverage on device.

## Drive the renderer directly

Use `AdaEngineEmbeddable` from a SwiftUI visionOS application to display an AdaEngine
world in a full immersive space. [AdaExamples/ImmersiveGarden](https://github.com/AdaEngine/AdaExamples/tree/main/Examples/ImmersiveGarden) contains a runnable host.

Create an `ImmersiveSpace` containing a `CompositorLayer` configured with
`ImmersiveLayerConfiguration`. In the layer's callback, start a main-actor task,
create `AdaImmersiveRenderer`, and await its `run(setup:)`. Instantiate scene models
in `setup`, after renderer plugins and asset loading are ready. Keep and cancel the
task when the immersive space closes. `performWorldAccess` queues inspector edits
between frames; do not mutate the world from arbitrary SwiftUI callbacks.

The host converts ARKit world poses to Ada's +Z-forward coordinates and uses the
compositor's asymmetric per-eye projections. Native projections accept right-handed
view-space input, so the host explicitly mirrors input Z before adapting their depth;
the compositor's NDC convention alone does not convert camera handedness. Ada's offscreen pipelines use forward
Z; the final Metal pass converts depth back to reverse Z for system composition.
The host submits the compositor pass through SAGA's Metal queue to preserve GPU resource ordering.

`SpatialGrabbable` marks root entities with local bounds. `SpatialInput` provides
active grip poses and optional selection rays. `SpatialInteractionSystem` updates
transforms and publishes `SpatialSelection` for inspectors. The platform-independent
interaction path can be tested without ARKit or a headset.

The host requires visionOS 26 and enables system foveation when supported. Use
`ImmersiveLayerConfiguration(enablesFoveation: false)` for a full-resolution comparison.
The simulator falls back to rendering without foveation. Each eye snapshots its
current drawable rate map, including the correct layer in a layered layout.

The main geometry pass renders four G-buffers and depth at variable rasterization
rates. A nearest-sample resolve expands them into logical screen coordinates before
SSAO, environment compositing, antialiasing and scene overlays. The final presentation
pass applies the drawable map again and converts forward depth to reverse depth.
Geometry scratch textures and resolve pipelines are reused; rate-map parameters
are immutable per frame. Foveation replaces spatial/temporal upscaling for these cameras.

Eye passes remain sequential with GPU fences because they share uniform scratch.
Screen-space effects still run at full logical resolution, and resolving the buffers
adds bandwidth cost. A performance gain requires measurement on Vision Pro; simulator
launch alone cannot establish foveation quality, stereo alignment or gaze-driven savings.
Capture-target drawables are not rendered yet.

For a layered rate map, SAGA specializes the WESL vertex stage during Metal
code generation and writes the selected eye layer to `render_target_array_index`.
Single-layer rate maps use the ordinary vertex stage. Custom WESL geometry
shaders use the same SAGA pipeline and shader interface.

## Reuse AdaUI panels in spatial windows

SwiftUI owns window scenes and immersive presentation. Existing AdaUI panels keep
their view models, `@State`, bindings, input handling and rendering inside `AdaUIHost`
from `AdaEngineEmbeddable` (UIKit platforms, including visionOS).

Inside a visionOS editor target, an existing panel can be composed as follows:

```swift
SwiftUI.WindowGroup(id: "inspector") {
    AdaUIHost(assetBundle: .module) {
        EditorInspectorSidebar(viewModel: sharedInspectorViewModel)
    }
}
```

Add the `AdaEngineEmbeddable` product to that target's dependencies. Share the same
editor view model with the scene and other panels; do not mirror editor state into
a second SwiftUI implementation. The host reconciles updated root content while
retaining AdaUI local state and node identity. It owns a separate input/window
manager, acquires only its own drawable, and stops when SwiftUI dismantles the view.

`ImmersiveGarden` demonstrates this split with an AdaUI tools panel and the original
`GardenWorkspace`. This validates the bridge; it does not yet port the full Ada Studio
application or all native panel controls to visionOS.

## Load panels from scene entities

Install the UI runtime in the same world that owns the board. A script uses a project-relative path under Sources. A .ui source uses the resource root.

```swift
@MainActor
func installLabel(in world: World, project: URL, board: Entity) {
    let runtime = UIComponentRuntime(resourceRoot: project.appendingPathComponent("Assets"))
    runtime.enableAdaScript(sourceRoot: project)
    world.insertResource(UIComponentRuntimeResource(runtime))
    let label = world.spawn("Label")
    board.addChild(label)
    label.components[Transform.self] = Transform(position: [0, 0.25, 0])
    var ui = UIComponent(source: .init(kind: .script, path: "Sources/UI/Hero.ada",
                                        identifier: "HeroPanels"), behaviour: .worldSpace)
    ui.placement.depthTest = true
    ui.scriptBindingContext?.on("choose") { _ in print("Chosen") }
    label.components[UIComponent.self] = ui
}
```

Call this once from the SpatialView setup closure. Reuse an existing runtime when installing more panels. ImmersiveSpace discovers components automatically and shares retained textures and a single billboard pose across both eyes. A custom offscreen camera host can install `ScenePanelPlugin()` after the camera, render world and UI plugins. DefaultPlugins already includes it. Pointer routing uses the highest render order active camera. Scene ray occlusion uses opaque CPU mesh triangles, so custom shader displacement and alpha masks can differ from GPU results. See [World Space in Studio](doc:StudioUIScenes#Place-UI-in-a-3D-scene).
