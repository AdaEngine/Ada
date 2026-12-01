# Ada Studio changelog

## 1.0.1 (unreleased)

### Build levels and animate characters

- Build editable 3D levels with CSG solids and cuts, sculpt mesh or heightfield terrain, and place decals on primitives and static or rigid meshes in the desktop viewport. [CSG](https://github.com/AdaEngine/Ada/pull/228) · [Terrain](https://github.com/AdaEngine/Ada/pull/210) · [Decal placement](https://github.com/AdaEngine/Ada/blob/98ab5309e/Sources/AdaEngine/AdaEngine.docc/Articles/3D/Decals.md#place-a-decal-in-ada-studio)
- Edit skeletal animation on the timeline and in the animation graph, pose characters with Full Body IK and the bundled humanoid rig, and configure 3D character locomotion. [Animation](https://github.com/AdaEngine/Ada/pull/209) · [Full Body IK](https://github.com/AdaEngine/Ada/pull/246) · [Locomotion](https://github.com/AdaEngine/Ada/pull/226)
- Create reusable materials in Shader Graph, edit sprite animation clips, preview Spine 2D skeletons, and import MagicaVoxel models. [Shader Graph](https://github.com/AdaEngine/Ada/pull/198) · [Sprite editor](https://github.com/AdaEngine/Ada/commit/b5400a5cd) · [Spine](https://github.com/AdaEngine/Ada/commit/e5d10f89f) · [MagicaVoxel](https://github.com/AdaEngine/Ada/commit/dd1960572)
- Edit 2D Particle FX emitters and lifetime curves with a live preview. The UI Designer also supports responsive free placement of elements. [Particle FX](https://github.com/AdaEngine/Ada/blob/98ab5309e/Documentation/ParticleFX.md) · [UI Designer](https://github.com/AdaEngine/Ada/commit/a536989e3)
- Choose Neutral or Filmic in the Environment 3D inspector. New Camera 3D entities start with Filmic, which enables auto exposure, bloom, and vignette. [Camera looks](https://github.com/AdaEngine/Ada/pull/249)
- Generate character motion with the optional Kimodo extension. It requires a compatible standalone Windows x64 build, the signed extension, and WSL 2 with NVIDIA CUDA support. [Kimodo setup](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/Documentation/AnimationAuthoring.md#generate-an-animation-with-kimodo-on-windows)

### Workspace and Ada AI

- Common scene edits now update the native viewport in place. Drag numeric fields horizontally to adjust them, and click a reference count above an AdaScript or Swift declaration to jump to its uses. [Live scene edits](https://github.com/AdaEngine/Ada/pull/235) · [Numeric fields](https://github.com/AdaEngine/Ada/pull/247) · [Code references](https://github.com/AdaEngine/Ada/pull/244)
- The Agent chat supports file drops and scene annotations, with clearer activity and smoother typing and scrolling. Connect local MCP servers to Ada AI on desktop, generate images through Codex, or create editable pixel-art recipes and animated sprite sheets. [Chat improvements](https://github.com/AdaEngine/Ada/pull/239) · [Scene annotations](https://github.com/AdaEngine/Ada/pull/238) · [File drops](https://github.com/AdaEngine/Ada/commit/5b30cd2e4) · [Chat performance](https://github.com/AdaEngine/Ada/commit/38f368b18) · [MCP](https://github.com/AdaEngine/Ada/pull/227) · [Image generation](https://github.com/AdaEngine/Ada/pull/237) · [Pixel art](https://github.com/AdaEngine/Ada/pull/223)
- Studio Tools API 4 adds permission-based network access for gallery plugins. The external asset library can use a separate Fab plugin to browse listings and bring supported 3D downloads into a project. [Asset galleries and Fab](https://github.com/AdaEngine/Ada/pull/241)
- Connect UI scene events to AdaScript handlers. Studio can also run AdaScript `@test` functions from the tests panel. [UI handlers](https://github.com/AdaEngine/Ada/pull/244) · [Studio tests](https://github.com/AdaEngine/Ada/commit/2ee38579a)

### Platforms and automation

- Added a standalone Windows editor with native window controls and file drops, local project tools, and a portable ZIP packaging workflow. The Windows CLI can inspect and validate projects without opening the editor. [Windows editor guide](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/README.md#windows) · [Windows packaging](https://github.com/AdaEngine/Ada/commit/4e8578aea)
- Use `adastudio` to manage projects, assets, and plugins, validate projects, run tests, and deploy to Android. The CLI also offers commands for an open desktop workspace, MCP and agent skill setup, and offline documentation. Command availability varies by platform. [CLI launchers](https://github.com/AdaEngine/Ada/pull/232) · [Expanded CLI](https://github.com/AdaEngine/Ada/pull/248) · [CLI guide](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/Documentation/CLI.md)
- The Windows launcher can install a release from GitHub and verifies the archive checksum before extraction. [Windows installation](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/Documentation/CLI.md#install-a-windows-release)
- Ada Studio Web uses the AdaWebPlayer for its viewport and Play. Playground opens new 3D projects with an Empty 3D starter and reduces WebGPU frame overhead. [Studio Web](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/Documentation/StudioWeb.md) · [Playground](https://github.com/AdaEngine/Ada/pull/242)
- Added an Android host for Studio Mobile with project browsing, editing, and embedded AdaScript Play. Standalone Studio on macOS and Windows can export Android builds with the configured Android toolchain. [Studio Mobile on Android](https://github.com/AdaEngine/Ada/commit/ca175158b) · [Android export](https://github.com/AdaEngine/Ada/blob/98ab5309e/Editor/Documentation/Android.md)

### Fixes and performance

- Fixed a Vulkan startup crash on Windows, a window startup issue on macOS, and a Windows file-drop compilation failure. [Windows startup](https://github.com/AdaEngine/Ada/pull/220) · [macOS startup](https://github.com/AdaEngine/Ada/pull/221) · [File drop](https://github.com/AdaEngine/Ada/pull/243)
- Reduced rendering and interaction overhead, improved Windows viewport performance, and fixed an ECS race in agent-driven Play scenarios. [Rendering and interaction](https://github.com/AdaEngine/Ada/pull/222) · [Windows performance](https://github.com/AdaEngine/Ada/pull/231) · [Play stability](https://github.com/AdaEngine/Ada/pull/240)

[Full changelog since Ada Studio 1.0.0 build 20261013](https://github.com/AdaEngine/Ada/compare/editor-v1.0.0-20261013...98ab5309e9624a39e6dd85b920607aba84d0c3f0)
