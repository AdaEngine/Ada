# SAGA renderer and WESL shader cutover

Status: Proposed.

This proposal supersedes the end state in [the initial SAGA migration design](saga-migration.md) and builds on the [built-in shader migration](wesl-builtin-shader-migration.md). The existing work in both checkouts is the starting point.

## Starting point and cutover order

- AdaEngine `514794db8` already has a shared SAGA adapter and a browser export that opens the SAGA host by default. The Vulkan backend has native window adapters, but the default on Windows, Linux, and Android still uses Swan/Dawn unless built with `ADAENGINE_SAGA_NATIVE=1`. Apple still uses AdaEngine's existing Metal backend. The browser smoke golden covers one scene; it does not establish parity across engines or platforms.
- The local SAGA checkout at `cc2aacc` does not export `SAGAWebHost` or provide the `makePresentableDevice`, `addSurface`, and `removeSurface` Vulkan APIs required by this AdaEngine checkout. Identify and pin a compatible SAGA revision, or land and validate the missing API there, before switching native defaults. Verify the product graph and browser host assets from a clean checkout in CI.
- Enable defaults platform by platform once the production build and presentation checks pass. Use Windows Vulkan and the existing browser smoke as the first verification targets; exercise Linux and Android on their own hosts and coordinate Apple separately. Keep the old native path available during verification. Remove it after the affected platforms pass their cutover checks.

## Runtime and platform ownership

AdaRender retains its public rendering interfaces. SAGA owns GPU resources, shader compilation for its backends, submission and presentation. AdaRender adapts its encoders to SAGA command lists and preserves resource lifetimes across queued work, including resize, surface replacement, device shutdown and readback. Headless configurations continue to work without a graphics device.

| Platform | Default rendering path | Validation owner |
| --- | --- | --- |
| Windows | SAGA Vulkan with native window presentation | Codex |
| Linux | SAGA Vulkan with native window presentation | Codex |
| Android | SAGA Vulkan with Android surface lifecycle integration | Codex |
| Web | SAGA WebGPU with the packaged browser host | Codex |
| Apple | SAGA Metal | Contributor on Apple hardware |

Vulkan on Windows reuses the existing adapter and lets Windows, Linux and Android share native rendering code. Windows-specific GPU integrations, including enabled DLSS configurations, need verified SAGA support or an explicit scope decision before retiring their current path. Changes to SAGA can supply missing capabilities. Keep Apple-specific runtime work with the contributor while coordinating changes to shared interfaces and manifests.

Engine apps, Studio, standalone players and exported games select SAGA through their normal entry points without a renderer flag. Package the matching SAGA dependencies and web host assets with each distribution. Keep the sibling checkout and `ADAENGINE_SAGA_PACKAGE_PATH` for local development. Release and CI builds resolve a reproducible SAGA revision, including when built outside the development checkout.

## Shaders and project compatibility

Use WESL for modular shader sources and variants, and WGSL for standalone sources and generated entry points. Migrate engine and Studio shaders, material templates, Shader Graph generation and baking, and build-time export variants. Generate reflection from the WESL/WGSL pipeline and preserve resource layouts, entry points and diagnostics. SAGA can compile target artifacts such as SPIR-V for Vulkan.

Existing scenes, built-in materials and editable Shader Graphs retain their behavior. Rebuild older baked Shader Graph artifacts from source and diagnose stale artifacts when the source is unavailable. Projects with handwritten GLSL receive an actionable migration diagnostic and a guide for porting to WESL/WGSL. The completed cutover removes GLSL, Swan/Dawn and Tint from rendering and export dependencies, tooling and distribution payloads.

## Acceptance

- Build and launch the engine, Studio and applicable players through documented default entry points. Build each supported export through its production command and run the result, including browser and Android exports. Check that build manifests and shipped assets resolve to SAGA.
- Run GPU pixel readback tests against established references with existing tolerances where scenes are comparable. Cover 2D sprites, text and UI, 3D materials and Shader Graphs, shadows, post-processing and compute-driven passes. Extend the browser smoke golden with representative coverage and compare new backend captures against known-good output before adopting references. Review any intended pixel differences with the contributor.
- Capture presented frames from Studio and exported players on the platforms where they ship. Exercise resize and surface recreation, and exercise Android pause/resume. Offscreen pixel tests complement these presentation checks. Record the command, platform, GPU/backend, reference, threshold, and diff or capture path for each run.
- Run contribution validation and independent review. Apple sign-off includes contributor-provided builds, presented frames and golden results. Any target without runtime evidence remains open.

## User documentation

Update the discoverable [WESL shaders article](../../Sources/AdaEngine/AdaEngine.docc/Articles/Developers/WESLShaders.md), linked from the [AdaEngine DocC catalog](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md), and the [tooling and export guide](../Tooling.md). Include a GLSL-to-WESL material example, Shader Graph rebaking instructions, and platform setup and export commands. Compile the shader example, run the documented export commands, and check DocC links and navigation before review.

## 2D camera post-effects

A window-backed SDR 2D camera can select one linked fragment. AdaCorePipelines orders the main draw, optional 2D lighting, viewport resolution, effect, UI and presentation. Only an opted-in view needs an effect destination and, when scaling, a separate resolved source. The HUD stays outside the sampled image. Camera-local coordinates begin at the top left. The native WESL and Godot screen import paths share the SAGA artifact and runtime. See the [camera contract](../../specs/032-camera-post-effects/spec.md) for mode exclusions and evidence requirements.

## Studio source shaders

Studio owns the editable .gdshader and .wesl source, explicit Sprite or 2D Camera target, dependency fingerprint and component overrides. A Sprite WESL root supplies sprite(uv, tint). Its generated adapter uses transformed atlas UVs, bounded texture sampling and straight tint. The host baker validates both sprite layouts through SAGA. Camera roots supply effect(uv) and use the existing scene pass. Both formats produce the same target-specific assets.

Only a successful explicit import publishes a validated project dependency. The scene viewport can temporarily resolve an unsaved program for a matching reference. Play and exported games load the saved .canvasmaterial or .cameraeffect and never need the host toolchain. See the [Studio shader guide](../../Editor/Documentation/ShaderEditor.md) and [authoring contract](../../specs/033-studio-godot-shaders/spec.md).

## Synchronized macOS presentation

AdaRender owns at most two color attachments per synchronized macOS window. Each acquisition reserves a slot. Render-ready slots enter the ordered SAGA bridge in acquisition order. An abandoned slot returns to the pool. Resize invalidates unsubmitted reservations and keeps submitted attachments until their tickets retire. Surface removal snapshots tickets after their queue-ordered submission and waits off the bridge so other windows can continue.

Frames that can load prior window pixels reuse the last submitted slot. In a multi-window world, keep an unavailable window request pending while peers acquire their drawables. [The presentation design](../../specs/076-macos-metal-presentation/spec.md) defines the paired timing and image checks against the pinned SAGA baseline.

SAGA accepts two pipelined presentations per device and [acquires native macOS drawables on a worker](https://github.com/AdaEngine/SAGA/pull/24). Ada configures three native drawables for each synchronized surface after SAGA attaches the layer and before the window can submit work. SAGA captures the host drawable count at attachment and restores it at detach. The two Ada backbuffers manage scene color ownership independently of the native drawable pool.
