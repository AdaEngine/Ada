# AdaEngine 1.1 release guides

Find the editor controls, setup instructions, and rendering options introduced with AdaEngine and Ada Studio 1.1.

## Terrain authoring

In a native Studio scene, open **Terrain** from the viewport toolbar. Select Mesh Terrain for mesh-based modelling or Heightfield for a heightfield workflow. Use **Sculpt** to raise, lower, or smooth the surface, and **Materials** to paint layers. Turn on ground collision when the terrain should affect gameplay.

## Dynamic global illumination

In the camera's Environment 3D settings, opt into the dynamic global illumination method. The method uses scene distance fields and a surface cache for indirect diffuse light. It is verified on Windows Vulkan. Linux Vulkan and macOS Metal support is enabled pending hardware verification. Web and mobile retain ordinary lighting.

## Ada Playground

Create a 2D or 3D starter project in Playground, or open a supported repository project from the project menu. Edit the scene and select **Play** to run it in the browser. The browser viewport and Play use AdaWebPlayer on WebGPU.

## Animation authoring

Open an animation library for a character and select a clip from the Animator. Use **Timeline** to inspect keyframes, **Curves** for interpolation, and **Animation Graph** to compose playback. On a humanoid rig, set Full Body IK goals such as a hand target and planted feet, then key the rig controls in **Rig Keys**.

## SAGA

AdaEngine uses SAGA to render through Metal on supported Apple platforms, Vulkan on Windows, Linux, and Android, and WebGPU in the browser. Use WESL for custom shaders. Test on the backend your project ships on, since optional rendering features depend on the target.

## 3D rendering

Set material roughness, metallic, and normal inputs in the material. Configure sky, clouds, shadows, and camera effects in Environment 3D. Interactive path tracing is opt-in. Hardware ray queries require a supported desktop Vulkan device.

## Meshlets

Meshlets group model triangles for GPU visibility culling. Use prepared model assets and opt into meshlet rendering where supported. The **Meshlets** debug view assigns colors to cluster IDs and shows unsupported surfaces in gray. Use normal shaded output when profiling culling costs.

## LUTs and color curves

Open **Environment 3D → Color Correction** on the camera. Choose **Curves** to adjust Master RGB or an individual channel. Choose **LUT** to apply a horizontal-strip texture. Adjust **Correction Strength** to blend the graded result with the original image.

## Faster editing and Play

Use the native scene viewport to adjust entity values and inspect updates in place. In browser projects, use **Play** to verify gameplay. For performance comparisons, keep the same scene, camera, resolution, and render mode and compare frame timing across repeated runs.

## Shader Graph

Create a Shader Graph asset, connect inputs and processing nodes to its output, and assign the resulting material to an object. Preview the material in Studio and test it in Play on the intended graphics backend.

## Shader IR and its graph

Use SAGA's `compileDOT` diagnostics to export a shader's validated intermediate representation as Graphviz DOT. The export can show declarations, dependencies, and structured control flow. Use `cfgOnly` when you only need the control-flow graph.

## Boolean blocks

In a 3D scene, choose **Add → CSG Group** in the hierarchy. Start with a solid and add another volume. Use **Union** to combine it with the original solid or **Difference** to cut a doorway or window. Keep the source blocks editable and enable collision on the result when it needs to block gameplay objects.

## Tweaks

Open the desktop **Tweaks** tab. Ask the agent to create a project control, or store its binding in a file under `Tweaks/`. A control can target a component field or an exported AdaScript field. The controls are saved with the project and can be used after the agent chat closes.

## Movie Maker

Open **Movie Maker** in the desktop toolbar. Choose **Project** for an AdaScript project's startup scene and systems or **Current Scene** for the editor's Scene Play path. Use **Current Scene** with Swift projects. Set the frame rate, resolution, duration, and output path to record a PNG sequence with optional WAV audio.

## Agent mode

Attach a file or annotate the scene to give the Studio agent context. Use the agent's available modes to ask questions, plan work, or apply project changes. On desktop, configure local MCP servers in Studio's agent settings when the project needs extra tools.

## Collaboration sessions

Start a session in desktop Studio or Playground and send the invitation to the intended guests. Guests can review the host's scene and follow another participant's camera. The session uses the Ada Cloud relay and requires supported signed-in clients.

## Fab and Kimodo

Use the Fab plugin to browse its catalog and import supported downloads.

### Kimodo setup

Kimodo is a separate motion-generation extension for compatible Windows x64 builds. Install the signed extension and set up WSL 2 with NVIDIA CUDA support. Open an animation workspace in Studio, then use the extension to generate a motion clip for the character.

## Ada Asset Store

Open the Asset Store from Studio's **Project** menu. Browse the catalog and its asset details, and check each asset's license and contents before bringing it into a project.

## Ada Cloud

Sign in to Ada Cloud for hosted project and collaboration workflows. For a playable build, prepare the project for its target and use the publication flow to create a shareable link.

## AdaScript

Organize scripts in modules and write systems and queries using annotations. Bind AdaUI events to AdaScript handlers. Mark tests with `@test` and run them from Studio or the CLI.

## Android

Use Studio Mobile on Android to open and play AdaScript projects. To export from desktop Studio, install and configure the required Android SDK and tools. Test the exported build on a device with the required graphics support.

## Windows and Linux

On Windows, use the native standalone editor or its CLI. On Linux, AdaEngine and Studio use X11 or XWayland and SAGA Vulkan. The Linux repository toolchain pin is Swift 6.3.2.

### Windows source builds

Install Swift 6.3.1 and MSVC 14.44 or later. From the repository root, run `python ada_tool.py doctor --profile studio` to check the toolchain. Then run `python ada_tool.py build studio`.

## Also in 1.1

### Box3D physics

Use the 3D physics plugin to simulate rigid bodies. Give movable objects a dynamic body and give floors and walls static colliders. Use raycasts or overlap queries for interactions such as ground checks and trigger volumes. See the [Box3D integration](https://github.com/AdaEngine/Ada/pull/117) and [3D physics queries](https://github.com/AdaEngine/Ada/pull/203).

### Recast navigation

Bake a navigation mesh from scene triangles with `AdaNavigationBaking`. Set the agent radius and walkable slope to match the character. Save the mesh as a `.navmesh` asset and query routes between points with `AdaNavigation` at runtime. See the [navigation guide](https://github.com/AdaEngine/Ada/blob/2c8b930e/Sources/AdaNavigation/AdaNavigation.docc/AdaNavigation.md).

### 3D decals

Use <doc:Decals> to place marks, signs, or surface details on opaque 3D geometry. The guide covers the desktop Studio placement tool and the gameplay APIs for moving and deforming receivers.

### Spine 2D preview

Import a Spine 4.2 skeleton with its atlas and texture pages, then open the skeleton in desktop Studio. Select an animation and skin, play or pause the preview, and toggle the bone overlay. Use **Add to Scene** to place the character. See [Spine 2D in Studio](https://github.com/AdaEngine/Ada/blob/2c8b930e/Editor/Documentation/Spine2D.md).

### Aseprite animation

Export a sprite sheet from Aseprite as a PNG with JSON Data in **Array** layout. Leave **Trim** and **Rotation** off and keep the PNG and JSON together. In Studio, open a Sprite Animation resource and select **Import from Aseprite**. Frame tags become named clips and frame timings carry over into playback. See the [Aseprite import guide](https://github.com/AdaEngine/Ada/blob/2c8b930e/Documentation/SpriteAnimation.md#aseprite).

### Particle FX

In Studio choose **New File → Resources → Particle FX** and open the `.particles` asset. Edit emitters, shape the size and opacity curves over each particle's lifetime, and play the preview before adding the effect to a scene. See the [Particle FX guide](https://github.com/AdaEngine/Ada/blob/2c8b930e/Documentation/ParticleFX.md).

### Pixel-perfect camera

Enable **Pixel Perfect** on a 2D camera and set the art resolution. Select **Integer** scaling to keep output pixels aligned when the window is large enough. Nearest sampling scales the scene, while AdaUI draws at the output resolution. See the [pixel-perfect rendering guide](https://github.com/AdaEngine/Ada/blob/2c8b930e/Documentation/PixelPerfect.md).

## See Also

- <doc:Terrain>
- <doc:DynamicGlobalIllumination>
- <doc:AnimationAuthoring>
- <doc:MovieMaker>
- <doc:WESLShaders>
