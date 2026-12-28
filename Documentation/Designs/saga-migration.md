# Migrate AdaEngine rendering and shader translation to SAGA

Status: Proposed.

## Scope

Replace Swan/Dawn on AdaEngine's WebGPU rendering path with SAGA and replace Tint's SPIR-V-to-WGSL translation with SAGACompiler. Preserve existing shader inputs, materials, scenes, and the native Metal path. Keep existing GLSL compilation and reflection in this migration.

## Local dependency

Use a local SwiftPM dependency named SAGA. Resolve it from `ADAENGINE_SAGA_PACKAGE_PATH` when set, otherwise from the sibling `../SAGA` checkout for SAGA-enabled builds. Resolve the sibling relative to the AdaEngine manifest. Wire the compiler and platform-specific runtime products into their owning targets. Propagate the checkout path into staged builds and CI, with a clear missing-checkout diagnostic. Keep headless builds independent of GPU runtime dependencies. A remote package or distribution strategy is outside this migration.

## Shader translation

Replace the Tint subprocess in `WGSLShaderCompiler` with SAGACompiler. Preserve entry point names, stages, binding layouts, diagnostics, and shader cache correctness. Exercise actual AdaEngine GLSL/SPIR-V inputs and validate emitted WGSL in the browser. Migrate the export and shader preparation callers before removing Tint installation, bootstrap, plugin and CI wiring.

## Rendering

Adapt the existing AdaRender backend boundary to SAGA. Use SAGAWebGPU for browser canvas rendering. Evaluate the local SAGAD3D12 and SAGAVulkan implementations against AdaEngine's native platform requirements before selecting them for Windows and other affected native builds. The checkout contains native implementation code, while its README lists only Metal and browser WebGPU as verified runtime paths. Treat native availability, presentation and feature parity as validation requirements.

Migrate shader translation first, then switch rendering paths as each passes its platform checks. Keep Swan/Dawn on paths awaiting parity during the transition. Before final removal, cover presentation and resize, render and compute passes, resource lifetime, uploads and readback, and existing Windows DLSS interop where enabled. Any supported behavior that requires a scope change returns for approval.

## Acceptance and documentation

- Local checkout resolution works from the root package, Studio, web export and CI, including an override path containing spaces.
- Production shaders compile with the intended entry points and bindings. Browser export runs through real WebGPU, and native and browser render checks pass against existing golden references within their existing tolerances.
- Existing Metal and headless builds pass. Every Dawn-backed configuration has a validated replacement before its dependency and packaging wiring are removed.
- Update the existing setup and build instructions in [Documentation/Tooling.md](../Tooling.md), including local checkout layout, override usage, supported platforms and verified Windows Studio and WASM commands. Check links and run those commands through their documented entry points.

## Addendum: Backend slice 1 — SAGAWebGPU for browser/WASM (proposed, awaiting approval)

Status: Proposed. No code is changed until this is approved.

### Findings

- Swan is used by about 6,000 lines in `Sources/AdaRender/Backends/WebGPU` (30 files) plus `WindowsApplication`, `LinuxApplication`, `RenderEngine` and `WGSLReflection`.
- AdaRender's backend is synchronous and object-oriented, written against Swan's WebGPU-style `GPUDevice`, `GPUBuffer`, `GPUTexture` and encoders.
- SAGA's `Device` is an `actor` with `async throws` creation calls returning `ResourceID` handles, and a `CommandList`/submission model. `SAGAWebGPU` currently contains only `BrowserBackend` and `BrowserComputeBackend`.
- The two models differ in threading, resource ownership and command recording, so this is an adapter layer, not a mechanical rename.

### Proposed approach

1. Add a `SAGARenderBackend` inside AdaRender (browser-only, `#if SAGA_WEBGPU`) implementing the existing `RenderBackend`/`RenderDevice` protocols, leaving the Swan backend untouched.
2. Bridge sync AdaRender calls to SAGA with a resource-handle table: creation returns an AdaRender object immediately and finishes in the background; use is ordered through the command list, so no render-thread blocking.
3. Port in this order, each verified in the browser: swapchain/canvas presentation → buffers, textures, samplers → render pipelines and render pass → compute and the processors (visibility, shadow cull, meshlet, FSR) → readback and timestamp queries.
4. Select the backend per build: browser/WASM uses SAGA; native keeps Swan until slices 2 (Windows/Vulkan/D3D12) and 3 (shaders) pass parity.

### Validation

- Browser export renders the existing golden scenes within current tolerances and compute passes match.
- Existing Metal, headless and native Swan builds still pass.
- Each ported area has Swift Testing coverage written Red → Green first.

### Open decisions for the human

- Is the async-handle adapter acceptable, or should SAGA gain a synchronous resource API first?
- Features SAGAWebGPU lacks must be listed before porting (e.g. timestamp queries, pipeline disk cache, DLSS). Should missing ones block, or be disabled in the browser with a diagnostic?

### Addendum findings after starting slice 1 (blocker, needs decision)

- `SAGAWebGPU` is only a thin `BrowserBackend` that forwards to a `BrowserGPUHost` protocol. The real host (`WebGPUHost`, a binary opcode/packet RPC to JavaScript, about 590 lines) and its JS bridge (`web/webgpu.mjs`, `reactor.mjs`) live in the `SAGAWebDiagnostic` executable, not in a library product. AdaEngine cannot depend on them as-is.
- SAGA submits declarative command lists (pipeline, bindings, attachments per pass) through async RPC. AdaRender uses stateful immediate encoders (`setPipeline`, `setVertexBuffer`, `draw`). The adapter must record state per draw and flush it as a SAGA command list.
- Prerequisite in the SAGA repository: promote the browser host and JS bridge to a library product (for example `SAGAWebHost`) and ship the JS files with it. This is a scope change that needs approval.

### Implementation status: browser backend (slice 1)

- SAGA: `SAGAWebHost` library (opcode host plus pluggable `BrowserTransport`), `makeWebDeviceCapabilities`, and `host.attachCanvas` / `openWebGPU(null, { deferCanvas: true })` in `web/webgpu.mjs`.
- AdaRender: `Backends/SAGA` implements `RenderBackend`/`RenderDevice` for browser/WASM behind `SAGA_WEBGPU`. A page that defines `globalThis.__adaSAGAHost` renders through SAGA; otherwise Swan is used. The web export opens the host when the URL has `?renderer=saga` and ships `saga-webgpu.mjs` from the SAGA checkout.
- Sync AdaRender calls reach SAGA's async `Device` through `OrderedGPUWorkQueue`; a window is an offscreen texture copied to the canvas on present; each draw becomes one SAGA render command, and clear-only passes draw a degenerate triangle.
- Not yet supported on this backend: indirect/multi-draw, FSR/DLSS upscalers, GPU visibility/shadow/meshlet processors, timestamp queries, cube/array texture views, stencil-only attachments. The device reports these as unsupported.
- Remaining before Swan can be removed: browser golden-frame parity, the native Windows/Metal/Android backends, the shader migration, Shader Graph, and removal of Tint and Dawn wiring.

### Browser verification log

- 2026-11-12: `AdaWebPlayer` exported through `export-web` and packed with a small 3D project (camera with `Environment3D`, sun, three lit meshes). Loaded in Chromium at `?renderer=saga&solo=1`, the SAGA backend presented frames (`host.metrics().presentedFrames` 144 at 1369×829) and showed the sky and the three meshes. This is a smoke check, not golden-frame parity.
- Observed gaps: the 30×30 floor plane is not visible, and surfaces look darker than expected; both need investigation against the Swan path (the Swan path rendered only a blank dark canvas in the same browser session, so it could not serve as the reference there).
- Web Player fix made on the way: it now accepts `AdaCorePipelines.Environment3D`, `AdaScene.ScriptableComponents` and `AdaUI.CompanionPanel`.
- With `?sagadebug` (waits for each submission and logs `takeUncapturedErrors`), the smoke scene produced no SAGA device errors. The missing floor and dark shading are therefore not explained by a SAGA validation failure; they may come from the test scene (sun orientation, plane facing) and need a reference render to settle. The Swan browser path traps in `WGPUShadowCullProcessor.encode` in this session, so it cannot serve as that reference without a Swan-side fix.

### Browser parity check (smoke scene)

Scene: [Tests/WebGolden/SAGASmoke](../../Tests/WebGolden/SAGASmoke/README.md) (camera with `Environment3D`, sun with shadows, a floor, two cubes and a sphere).
Reference captures from the same bundle and browser: [Swan](assets/saga-browser-parity/swan.jpg) and [SAGA](assets/saga-browser-parity/saga.jpg).

Findings fixed while making SAGA match Swan:

1. **Front-face winding.** An unset `frontFaceWinding` means clockwise on the other backends; SAGA pipelines defaulted to counter-clockwise, which culled the visible faces (dark shading, missing floor).
2. **Attachment stores.** SAGA runs each draw as its own render pass, so a pass that declares "don't store" left later draws of the same AdaRender pass with undefined depth. Draws now always store attachments (only one of three shadows appeared before the fix).
3. **Swan in the browser.** `WGPUShadowCullProcessor` traps in WASM; the Swan device now reports no GPU shadow cull there so it can serve as the reference.

Comparison is visual: floor, cube/sphere shading and all three cast shadows match. It is not an automated golden-frame test: WebGPU canvases read back blank from the page, so a pixel capture needs an engine-side readback hook in the host (`present`) or a headless browser harness. That remains to do before Swan can be removed from the browser path.

Debug aids (opt in with `?sagadebug`): waits for every submission, prints SAGA device errors, and prints once per pipeline the declared versus bound resources and vertex layout.

### Golden-frame test (browser)

- SAGA's JS host exposes `host.captureNextFrame()` (reads the presented texture back to RGBA) and `web/golden.mjs` provides `captureStable`, `checkGolden`, `compareFrames` and PNG helpers. The export ships them as `saga-webgpu.mjs` and `saga-golden.mjs`.
- Reference: `Tests/AdaEngineTests/GoldenFrames/saga-browser/smoke-160x96.png`, recorded from the frame that visually matched Swan. A fresh page load reproduces it exactly (mean error 0); a frame darkened to half brightness fails (mean error about 76), so the check detects regressions.
- Runner: `node script/web_golden_saga.mjs <bundle> [--record]` (needs `playwright-core` and a WebGPU Chromium). It has not been executed end to end in this environment because no browser automation package is installed; the same helpers were run in the in-app browser instead.
- Open: the reference is a SAGA self-golden validated by eye against Swan on this one scene; Swan frames cannot be captured the same way (its canvas reads back blank), so there is no automated cross-backend diff yet.

### Status: browser builds no longer link Swan

- `AdaWebPlayer` builds for wasm without Swan's `WebGPU` product (Package.swift limits it to Apple, Linux, Windows and Android). The built wasm contains no `WebGPUWasm` references. The WASM shader-loading paths key on `WEBGPU_ENABLED` instead of `canImport(WebGPU)`.
- The web export always opens SAGA's host and fails with a clear message when no SAGA checkout is found. `?renderer=swan` no longer exists.
- Golden check on the default URL passes against `smoke-160x96.png` (mean error 0) with the Swan-free build.
- Still on Swan/Dawn: native Windows, Linux and Android WebGPU. Still GLSL: the ten shaders listed in the shader migration plan.

### Status: native Vulkan adapter (offscreen)

- The SAGA adapter is shared by the browser and native builds (`SAGA_RENDER`). The device factory and shader format are injected: WGSL for the browser, SPIR-V for Vulkan. `SAGAShader` accepts WGSL source and SPIR-V.
- `ADAENGINE_SAGA_NATIVE=1` builds AdaRender with SAGA's Vulkan runtime on Windows and Linux. It does not need Swan, so it also builds with `ADAENGINE_HEADLESS=1`, which avoids the Dawn artifact download.
- `SAGAVulkanDeviceTests` (3 tests) pass on the Windows Vulkan device: buffer round trip, offset write, and a render pass that draws a fullscreen triangle into an `rgba8` texture and reads back the expected pixel colors. The run reported no SAGA device errors.
- Not done on native: a `RenderBackend` that creates windows. SAGA's Vulkan device must be created together with the window's surface, while the engine creates GPU resources before any window exists. The queued device factory can wait for the first surface, but capabilities are read synchronously, so a surface-less probe device or a deferred-capabilities design is needed first. Also open: engine GLSL/SPIR-V reflection and bindings on native, multiple render targets on D3D12, and Linux/Android/Metal.

## Native Vulkan renders the real 3D pipeline (status)

`Render3DGPUTests/SagaNative` renders the debug-view scene (four PBR spheres, sun with cascaded shadows, floor, SSAO,
screen-space reflection composite) on SAGA's Vulkan runtime through `flat3d.wesl` and the other WESL shaders:

```bash
ADAENGINE_GOLDEN_SAGA=1 ADAENGINE_SAGA_NATIVE=1 ADAENGINE_SAGA_WINDOWLESS=1 swift test --filter Render3DGPUTests/SagaNative
```

Getting there needed these changes:

- **SAGA Vulkan multiple render targets.** Pipelines, render passes, the planner and the recorder accept color targets at
  locations 1 to 7 (flat3d writes four). A location without a target is an unused attachment that writes nothing.
  Multisampled and resolving passes with extra targets are still rejected. `SAGAVulkanDeviceTests.aPassWritesEveryColorTarget`
  covers it on a real device.
- **SAGA Vulkan `float32-filterable` and `float32-blendable`** are reported from the adapter's format properties, so
  rgba32f depth/position buffers can be sampled with a filtering sampler.
- **SAGA sampled-texture capacity 16 -> 24** per stage. flat3d with lightmap and irradiance grid binds 17 textures.
- **One SAGA device.** `createLocalRenderDevice()` returns a device on the primary context. A resource id is only valid on
  the device that created it, and textures loaded through the "local" device are bound by the renderer's passes.
- **Windowless devices.** The primary device normally waits for the first window's surface. Offscreen tools and tests set
  `ADAENGINE_SAGA_WINDOWLESS=1` (or pass `windowless: true`) to create it without one.
- **Attachment lifetime.** A render pass keeps its attachment textures alive until its commands were built, because a
  texture destroys its GPU resource when it is released.

Diagnostics: `ADAENGINE_SAGA_DEBUG=1` prints device errors and each pipeline's declared and unbound resources;
`ADAENGINE_SAGA_TRACE=1` prints every queued job's origin as it begins, ends or fails.

Not verified yet: pixel parity with the Metal and WebGPU references (no reference exists for this backend, and
`ADAENGINE_GOLDEN_RECORD=1` would pin this GPU's output), other scenes, and presentation of the 3D scene to a window.

### Shader Graph on the WESL templates (status)

The native renderer now compiles a Shader Graph through `ShaderGraph.compileWGSL()` and splices it into the surface
templates at their `// ADA_GRAPH_SOURCE_MARKER` line: `flat3d.wesl`, `directional_shadow_3d.wesl` (shadow and contact
depth alpha masks) and `motion_3d.wesl`. `ShaderModule.createWESL(source:packageRoot:features:)` links the generated
source in memory (`WESLHostCompiler.compile(source:...)`), so templates can import their package siblings. The graph's
local result variable is `ada_graph_result` because a template may import a binding called `surface`.

`Render3DGPUTests/SagaNative/aShaderGraphMaterialRendersThroughTheWESLTemplate` renders a graph-colored floor on Vulkan.

Still GLSL: sprite graphs (`SpriteGraphPipeline`), the offline baker (`AdaShaderGraphBaker`) and the web export, which
prelinks flat3d, mesh2d and canvas variants only as GLSL until the exporter links WESL. `ShaderGraphArchive` stays at
version 1: its fragments are keyed by GLSL source, so the version bump and the rejection of GLSL-era archives belong with
the baker port.

## Proposed WebGPU submission and render-pass batching

The November 29 Valley of winds profile uses the fixed release WASM player at
3200 × 1800 on hardware Apple WebGPU. A typical editor frame makes 11 queue
submissions and 11 calls to `onSubmittedWorkDone`. The four buffer-copy
submissions contain three individual copies and one group of four. Six render
submissions contain two groups of 25 passes, one group of two, and three single
passes. The final submission copies the backbuffer to the canvas. Across four
seconds of the instrumented run, the two 25-pass groups accounted for about
1.18 seconds of observed GPU-queue waits, the buffer-copy submissions for
0.44 seconds, and canvas presentation for 0.33 seconds. The profile also sees
CPU scheduling delay and therefore does not isolate GPU execution time.

### Follow-up measurement

A second trace inspected texture subresources, load/store operations, resolve
targets, and query usage. In all 113 samples of each 25-pass packet, the
attachment checks admitted one contiguous group. One packet uses a
1024 × 1024 RGBA32Float color target and depth/stencil for directional shadows.
The other writes four 3200 × 1800 RGBA16Float G-buffer targets and depth/stencil.
This count describes attachment compatibility. A production grouping still
has to verify per-draw state and resource usage.

A standalone Apple WebGPU microbenchmark alternated configurations and recorded
60 samples per case after warm-up. Grouping identical draws reduced the median
encode-to-completion interval from 1.3 to 0.4 ms for the shadow attachments
and from 1.6 to 0.8 ms for the G-buffer attachments. In a separate clear-only
test with 11 unchanged submissions, moving the wait to the end reduced the
median from 5.2 to 0.7 ms and p95 from 7.2 to 2.9 ms. These synthetic timings
compare mechanisms. The renderer still has to prove equivalent frames,
resource retirement, and latency on Valley of winds.

A delay probe on the real Valley of winds WASM fixture held the ten command
packet replies after GPU completion while preserving the presentation reply.
Two interleaved samples with a measured median hold of 2.4 ms per command
packet ran at 15.0 FPS, between 30.2 and 28.0 FPS samples without the hold.
The added delay is a sensitivity test. It establishes that the reply path is
on the critical path and does not predict the gain from an optimization.

There are two independent ordering gates. The SAGA Swift device advances a
regular backend operation after the preceding operation retires. The JS
host's FIFO error-scope lock currently spans encoding, the GPU fence, and
all scope pops. An early submission acknowledgement alone cannot release
the host lock. The browser must keep each push/pop sequence paired and release
the lock after its last pop has been issued. The pop promises still belong to
the original packet. Staging allocations and SAGA resource pins survive until
the relevant GPU completion fence, even after validation allows the next
submission to encode. A group needs bounded capacity and a flush at barriers,
including when no later frame arrives.

### Proposed order of changes

1. Coalesce consecutive draws within a validated WebGPU command packet when
   their attachments, resolve targets and pass-level state allow one render
   pass. Preserve load, clear and store operations, timestamps, occlusion
   queries, draw order, per-draw state and resource lifetime. Use separate
   passes whenever an equivalence check fails.
2. Measure again before changing where the host waits. If multiple GPU queue
   submissions remain a bottleneck, reuse SAGA's submitted-versus-retired
   separation for a bounded group of adjacent GPU-only work. Keep resources
   pinned until GPU completion. Readback, explicit fences, query results,
   error scopes, device loss, and canvas presentation retain their observable
   ordering and completion guarantees. GPU completion cannot be inferred
   from JavaScript command submission.
3. Reuse AdaRender's adjacent upload batching where the real trace shows
   consecutive WebGPU buffer writes. A draw, copy, readback, allocation or
   resource retirement closes a group at its ordered queue position. Validate
   each original write and preserve its offset, ordering, and error reporting.

The implementation belongs to AdaRender's upload bridge and SAGA's browser
host. AdaEngine pins a reviewed SAGA revision once the dependency changes
land. This is an internal renderer improvement with unchanged scene and
project contracts. The unrelated lost directional-light shadow distance is an
existing-contract WASM fix and is validated separately.

### Acceptance

- Compare the same release WASM, Chromium, hardware adapter and Valley of winds
  input against the existing baseline. Report editor idle and camera motion,
  Play, p50/p95 frame interval, input-to-camera time, time through two completed
  frames, render-pass count and GPU submissions/waits per frame. Repeat each
  workload after a consistent warm-up.
- Aim for sustained 60 FPS with a 16.7 ms frame budget at 3200 × 1800. Report
  the achieved result and residual bottleneck if any workload misses it.
- Retain existing SAGA browser golden-frame tolerances. Compare directional
  shadows at the same near and far camera positions, and verify buffer write
  ordering, readback, resource retirement and error paths.
- Run the browser SAGA WASM scenario and owning SAGA tests. If shared render
  code changes, run the AdaEngine GPU validation script on the applicable
  native backends and record any unavailable hardware checks.

## Proposed follow-up for browser frame overhead

The optimized WASM player still misses the 16.7 ms frame budget in Valley of
winds at 3200 × 1800. In a separate symbolicated Chromium profile, inclusive
sampled time under the Swift-to-JS WebGPU transport rose from 2.16 ms per
completed editor frame to 3.83 ms with camera input and 4.76 ms in Play.
Physics and scripting together accounted for about 0.32 ms per Play frame in
this fixture. Categories overlap and the profiler affects throughput.

A 220-move browser probe found that each Camera RPC produced 8.35–8.41 thousand
characters. On this scene the command changes the transient camera and then
serializes every editor entity. The measured native call took 2.0 ms at the
median and 3.7 ms at p95. WebGPU also creates and destroys approximately one
sampler per frame. The drawable-backed RenderTexture constructor creates a
default sampler even when wrapping the same GPU texture repeatedly.

A hardware WebGPU A–B–B–A check replaced copy-only upload packets with direct
queue writes. Explicit submits fell from about 11 to 7 per frame, while four
GPU waits remained. Play did not improve consistently and camera motion
regressed. All eight shadow captures were identical. The candidate was
discarded.

The next proposed slice removes repeated frame work without changing scene
settings or draw quality.

1. Give the transient camera request an opt-in compact reply with the camera
   matrix, projection, and optional orthographic zoom. Keep full replies for
   old clients. Keep full snapshots on scene load, hierarchy or transform
   changes, and any pick, focus or gizmo action that needs fresh entity data.
   Define the refresh rule for concurrent edits and disable the fast path if
   its state cannot be proven current.
2. Reuse the drawable wrapper's default sampler within its owning render
   device. A new device must allocate a new sampler, and the old sampler must
   remain valid for frames still in flight. Verify the sampler opcode drops
   out of steady state and render output remains equivalent.
3. Remeasure the bridge and scheduler after both changes. The performance
   budget remains 16.7 ms at 3200 × 1800 for editor idle, camera input and Play.
   Keep the existing A–B–B–A timings and near/far shadow image checks.

This proposal changes internal rendering and preview messages without adding
user configuration. Existing public user workflows and scene schemas stay
the same.

## Proposed follow-up for the environment composite

A hardware timestamp probe on the compact-camera WebGPU build identified the
first BGRA8 fullscreen pass after the G-buffer as the largest individual GPU
expense in Valley of winds at 3200 × 1800. Its median/p95 execution time was
4.64/5.89 ms during camera motion and 4.59/6.47 ms in Play. A separate
browser-only source marker identified the fragment shader as
`screen_space_reflection.wesl`. In an isolated A–B–B–A check, skipping the
position sample for pixels without a surface normal produced identical
shadow captures but no repeatable improvement during camera motion or Play.
Other native workloads were active, so the test cannot estimate a small
effect reliably.

The proposed production experiment is a specialized environment composite
for the exact set of frame-uniform features active on the default 3D template.
First record which branches the scene actually uses. Keep sky, foreground
compositing, exposure, tone mapping, and shadow response equivalent. Exclude
optional paths only when their existing runtime predicates already disable
them. Use the existing general pipeline for every unsupported combination,
including feature changes during editing, and avoid compilation in the frame
loop. Scope the prototype to WebGPU, with its baseline quality and resolution.

Measure hardware time for this pass with its attachment layout unchanged.
Run an interleaved 3200 × 1800 comparison on a machine without competing
graphics workloads, including the editor, continuous camera input, and Play.
Report FPS, p95 frame intervals, input latency and the existing near/far shadow
comparisons. Compare representative image effects with the existing SAGA
tolerances before adopting the variant. Scene settings and public APIs remain
compatible. Implementation of this specialization was explicitly approved by the user.

### Default template feature probe

Four captured frames each in Editor and Play reported the same uniform
predicates. Procedural sky and SSR were enabled. Ambient occlusion, height
and volumetric fog, bloom, LUT grading, vignette, automatic exposure, diffuse
GI, IBL, stars, physical atmosphere, clouds, and temporal HDR input were off.
The capture used a diagnostic-only color marker with black and white controls
and did not modify the exported runtime.

A separate single-pair diagnostic disabled only the two SSR trace predicates.
The median GPU time of the environment composite fell from 4.65 to 3.75 ms
during camera motion and from 4.67 to 3.78 ms in Play. FPS stayed close to the
original in both modes while the unchanged G-buffer took longer in the second
run. This probe estimates the importance of the SSR branch under a changing
load. It provides no evidence that disabling SSR will meet the frame budget.
The proposed variant must retain SSR and procedural sky for the default
template. Only inactive features may be compiled out.

### Framebuffer scaling probe

The same release WASM binary and shader bundle ran with the same 1600 × 900
CSS viewport, changing only the browser device scale. At 3200 × 1800, the
two normal camera runs measured 43–44 FPS and the Play runs measured
25–35 FPS under concurrent desktop workloads. At 1600 × 900, camera runs
measured 37–47 FPS and Play ran at 33–42 FPS. Both sizes retained six render
passes and four GPU waits per frame. None met the frame budget.

In a separate hardware timestamp probe, reducing the buffer to 1600 × 900
reduced composite p50 from 5.31 to 2.55 ms for camera motion and from 4.93
to 2.55 ms in Play. The G-buffer p50 fell from 2.34 to 1.27 ms and from
2.25 to 1.25 ms respectively. Even the lower-resolution diagnostic had a
median completed-frame interval of 18.7 ms in both modes. Production quality
and the 3200 × 1800 acceptance criterion are unchanged. Compare full-frame
timings alongside the composite because reducing raster cost cannot alone
account for the remaining frame budget.

## Proposed follow-up for AdaRender completion before canvas presentation

A browser hardware timeline showed that the canvas copy itself took about
0.44 ms in Play. The interval from the final timed render pass to that copy
was 1.30 ms at the median and 9.48 ms at p95. The following interval to the
next timed render pass also contains uninstrumented queue work and cannot be
classified as pure GPU idle time.

A tested SAGA-only experiment admitted presentation after command acceptance
and shared the canvas fence with pending retirements. It did not improve
repeatable frame throughput. All 553 matched presents across camera and Play
still entered the host after the final command-packet reply. The AdaRender
queue trace identified the preceding command-buffer job in 289 matched Play
frames. The job ended a median 0.20 ms after the host reply, and present
entered the host 0.10 ms after the job ended. Shadows remained byte-identical.
The first SAGA-only experiment was kept out of the dependency pin until the combined AdaRender path was measured.

The next proposed slice is to separate retirement-only callback and timing
work from queue admission inside the AdaRender browser path. Audit the final
drawable writer and all completion callers first. Preserve the existing
serial behavior for callbacks that provide CPU-visible dependencies or
mutate state consumed by the next queued operation. For eligible callbacks,
reuse the ordered retirement mechanism already used by the native path.
Retain buffers, textures and callbacks through real GPU completion and
keep errors, frame capture, explicit fences and teardown ordered. Verify in
the trace that present can actually enter the host before retirement of the
last renderer packet, then repeat the 3200 × 1800 A–B–B–A comparison, latency
measurements and shadow checks. The follow-up moved eligible texture completion callbacks to ordered
retirement. Serial completions still observe older retirements, and the
final surface writer retains its texture through completion.

At 3200 × 1800, the instrumented Play timeline observed early canvas
presentation admission in 310 of 312 matched frames versus zero of 265.
The A–B–B–A run measured 64.8–67.6 FPS during camera movement and
43.6–47.1 FPS in Play. The Play p95 frame interval was 49.6–51.0 ms.
All eight shadow captures matched their controls byte for byte.

## WASM frame performance comparison

The [Swift tech demo design](../../specs/077-wasm-frame-performance/spec.md)
extends browser performance checks to interactive 2D and 3D games. Compare
completed canvas copies and frame intervals at fixed quality and workload.
Keep simulation ticks, command submissions and browser callbacks separate.
Preserve existing player pacing, the two-presentation limit and retirement
guarantees. The earlier Studio measurements remain specific to their scenes.

On WASI an instanced list containing only ordered sprite runs shares the four UV
corners and depth within each run. Its instance stream stores center, size
and tint. A mixed list still uses the affine layout for all sprites to keep
one continuous range and the original draw order. See the [measurements](../../specs/077-wasm-frame-performance/results.md).
