# Shader Graph — Continuing Development on Another Computer

Status as of **October 23, 2026**. The implementation is still a draft.
Core layers 1–16 are implemented. Export (17) and final acceptance (18) are
partially complete. The feature has no global flag. Work is organized into
sequential commits, with scope boundaries and original criteria in the
[implementation breakdown](../docs/tbd/decompositions/2026-10-20-shader-graph.md).
The user API is documented in [ShaderGraph.md](ShaderGraph.md).

## Implemented

- Versioned graphs, type and cycle checks, deterministic lowering, GLSL,
  node-specific diagnostics, and uniform and texture bindings.
- Sprite and PBR, independent material instances, model material slots,
  alpha masking in shadow/depth/motion passes, and a shared pipeline cache.
- Native AdaUI editor with creation and opening, canvas, connections, Inspector,
  history and save, search, clipboard, groups and notes, English and Russian, and production preview.
- Time, UV, noise, math, vector channels, Select Value, and templates
  Sprite/PBR/Dissolve/UV Scroll.
- Real AdaScript VM and standalone ABI-3 AOT, including parameter reads and writes,
  graph assignment and clearing, query and scriptable component bindings,
  read-only access and borrowed-handle lifetimes. AOT respects `@access`.
- `.shadergraphlib`, exact WGSL lookup by generated source and defines,
  graph and texture preload, a host baker, and web exporter integration.
- Explicit resource scope during scene decoding before asset plugins start.
  A portable proxy exports primitive Mesh3D while keeping GPU mesh objects out of serialization.

## Next steps in order

1. **Integrate current `main` in a clean checkout.** Development began at
   `5b6085790a14fa8a7461804e53c7ae3547f3b543`. At handoff, `origin/main` was
   `94f3cd1ab8ea091d280e4b716f7d705225c560f2`. A preliminary `git merge-tree`
   resolved without conflicts. The merge or rebase and validation on the new base are pending.
   Leave unrelated uncommitted changes on the original computer.
2. **Diagnose the browser Player hang.** The fixture below exports successfully.
   HTTP returns 200 for WASM, scene, archive, and texture, and the page title updates,
   but the renderer consumes CPU and has yet to produce a confirmed game frame.
   `AppBuilder.waitForPluginLoad` now yields to the browser task via an async timer
   and checks cancellation. Native tests cover readiness and cancellation.
   Check browser startup stages, plugin readiness, archive and texture preload,
   and the first frame in standard Chromium to verify the fix.
   Compare the same export without a graph, then with Sprite and then PBR.
   The local in-app browser hung and stopped responding to automation,
   which limited the available evidence. The cause remains open.
3. **Complete native export.** Package-only macOS and web export passed.
   A standalone native executable built and logged `Native game ready`.
   Successful `.app` packaging and frame verification are pending. The last
   packaging test failed before building Player because `RenderEngine` was
   uninitialized in the harness. A headless setup was added, and package-only
   export passed on retry. Repeat real packaging with a separate child scratch
   directory as shown below, then launch the `.app` and verify Sprite, PBR, and AOT changes to `tint`.
4. **Verify primitive PBR export end to end.** The final additions were
   `PrimitiveMesh3DSource`, native exporter and scene loader branches, and codec tests.
   Check all five primitive kinds, shadows, independent overrides, and
   loading after moving the project. The current fixture has a Sprite scene and PBR
   graph asset. Add a 3D scene in Studio.
   Verify an imported GLB with material overrides separately.
5. **Expand baker and export tests.** Cover missing graphs and textures,
   invalid graphs, missing exact baked variants, Unicode and spaces in paths, inline
   scene graphs, and texture overrides. Check the full set of PBR feature masks.
   The baker handles base layer and morph combinations and texture masks from glTF
   extensions. Arbitrary authored PBR layer textures still need acceptance.
   Verify that export behavior is preserved for games without graphs. Scenes can
   currently trigger the baker build even without a graph. Check how child-process
   output is handled so large stderr output cannot block the pipe.
6. **Repeat full GPU validation with the machine awake.** The last expanded
   run of 214 tests hit a Dawn buffer-map timeout in the existing
   `sheenTexturesScaleTheirFactors` test while the machine was asleep for an extended period.
   Count that run as failed and retain the reference images. Rerun the affected test,
   then run full validation. Two plugin tests were added afterward.
7. **Repeat live Save → reopen → Play.** On macOS and iPad, verify
   Sprite/PBR, parameter changes without recompilation, texture reload,
   invalid graph → last valid preview → recovery, long Russian labels,
   split tabs and undo, and touch drag and scroll. The native editor preview
   already renders on both platforms. The first iPad Play was blank because early
   `@res://` resolution skipped the Sprite. The resource-scope fix has a test,
   and live Play still needs to be repeated with that fix.
8. **Measure regressions without graphs.** Release benchmark packages built,
   and baseline and changed measurements are pending. Compare batching, instancing,
   CPU, upload, GPU, and a heavy 3D scene on a quiet machine with identical settings.
   Then run the owning test targets and CI, and verify Windows, Linux, and other export
   platforms separately. Those platforms remain unverified in this PR.

## Reproducible fixture and initial checks

Run these commands from the engine root in a clean checkout. Keep both the shared
`.build` and its modules on the original machine and toolchain. Preserve the shared `.build` and use a separate scratch path for
each concurrent SwiftPM process.
Native validation used Xcode 26.6 / Swift 6.3.3. WebGPU and WASM require compatible
**Swift 6.3.2**, Swan/Dawn, and the `swift-6.3.2-RELEASE_wasm` SDK.
See [Tint setup](https://github.com/AdaEngine/Ada/blob/e2a0b8dc5b5dc7f5b4aae4cef5e91978d8e6cdf1/Tools/Tint/README.md). Check `swift --version` and
`swift sdk list`, and use an explicit `swift` path when switching toolchains.

```bash
export ADA_GRAPH_ROOT="$PWD"
export ADA_GRAPH_QA="$PWD/.build-tools/shader-graph-qa"
mkdir -p "$ADA_GRAPH_QA"
cp -R Editor/Tests/Fixtures/ShaderGraphSmoke "$ADA_GRAPH_QA/project"
python3 script/check_studio_localization.py
python3 script/shader_graph_validation_package.py "$ADA_GRAPH_QA/cpu-package"
swift test --package-path "$ADA_GRAPH_QA/cpu-package" \
  --scratch-path "$ADA_GRAPH_QA/cpu-build" --no-parallel -j 4
```

`shader_graph_validation_package.py` stages **production** test sources and
the real compiled C fixture, keeping QA hooks out of the app. Rerun staging after
editing tests. The canonical AOT source is
`Tests/AdaScriptAOTFixture/ShaderGraph.ada`. Regenerate it with the following command.
`python3 script/generate_shader_graph_fixture.py`.

```bash
export ADAENGINE_GRAVITY_PACKAGE_PATH="$ADA_GRAPH_ROOT/Sources/gravity-lang"
export ADAENGINE_SHADER_GRAPH_EXPORT_PROJECT="$ADA_GRAPH_QA/project"
export ADAENGINE_SHADER_GRAPH_EXPORT_OUTPUT="$ADA_GRAPH_QA/exports"
swift test --package-path Editor --scratch-path "$ADA_GRAPH_QA/editor-build" \
  --no-parallel -j 4 \
  --filter 'EditorShaderGraph|EditorNodeCanvas|EditorLocalizationTests'
```

The export test creates production packages only by default. To exercise macOS
packaging, set the following variables before rerunning `EditorShaderGraphExportTests`.

```bash
export ADAENGINE_SHADER_GRAPH_EXPORT_BUILD_NATIVE=1
export ADAENGINE_SHADER_GRAPH_NATIVE_SCRATCH="$ADA_GRAPH_QA/native-player-build"
swift test --package-path Editor --scratch-path "$ADA_GRAPH_QA/editor-build" \
  --no-parallel -j 4 --filter EditorShaderGraphExportTests
unset ADAENGINE_SHADER_GRAPH_EXPORT_BUILD_NATIVE
```

Use a different child scratch directory from the editor's to avoid a SwiftPM
lock. Create a fresh scratch directory when changing paths because PCM files and
modules contain absolute paths. The fixture has no prebuilt `.shadergraphlib`,
so validation must bake fresh variants.

Native Studio on macOS opens a copy of the fixture through the production loader.

```bash
ADA_EDITOR_STANDALONE_SWIFTPM=1 \
ADAENGINE_PACKAGE_PATH="$ADA_GRAPH_ROOT" \
ADA_EDITOR_SCRATCH="$ADA_GRAPH_QA/studio-build" \
ADA_EDITOR_APP_NAME='Shader Graph Studio' \
bash Editor/script/build_and_run.sh run \
  --editor-project="$ADA_GRAPH_QA/project" --mcp-port=39487
```

See the [Editor README](../README.md) for native Windows and Linux launch scripts
and required compiler and runtime overrides. Use platform-specific paths for app
bundles and executables.

Switch PATH to Swift 6.3.2 **before** running the WebGPU and WASM commands.

```bash
python3 script/ensure_tint.py --check
ADAENGINE_WEBGPU_SCRATCH="$ADA_GRAPH_QA/webgpu-build" \
  bash script/validate_webgpu.sh

cd "$ADA_GRAPH_QA/exports/web"
swift package --allow-writing-to-package-directory \
  --allow-network-connections all export-web --product AdaNativeGame \
  --scratch-path "$ADA_GRAPH_QA/wasm-build" \
  --swift-sdk swift-6.3.2-RELEASE_wasm --output "$ADA_GRAPH_QA/browser-player" --debug
python3 -m http.server 39489 --bind 127.0.0.1 --directory "$ADA_GRAPH_QA/browser-player"
```

Open `http://127.0.0.1:39489/` in Chromium and capture console and network output
and a screenshot of a real frame. Check for the checker texture and a fresh
`shaders.shadergraphlib` in GameAssets and its manifest. Verify playback after the
WASM build. The browser Studio **authoring UI** is outside this scope.

Use the same 3D benchmark command on baseline and feature branches in separate
checkouts and scratch directories, running one at a time.

```bash
ADAENGINE_PERF=1 ADAENGINE_GOLDEN_METAL=1 \
  swift test -c release -Xswiftc -enable-testing \
  --scratch-path "$ADA_GRAPH_QA/perf-build" --filter Render3DGPUTests/Benchmarks
```

## Handoff evidence

| Check | Result before handoff |
|---|---|
| Core schema/lowering/GLSL/material state | Focused suites passed. The owning AdaRender target passed 190 tests at an earlier stage. |
| Final editor resources/canvas/preview/localization and package-only export | 26 tests in 9 suites passed with the portable fixture and the latest changes. |
| VM, AOT, archive, and plugin readiness/cancellation | 24 tests in 6 suites passed before the final primitive proxy. |
| Final CPU/VM/AOT handoff package | 49 tests in 10 suites passed, including the portable primitive codec, real AOT, and plugin cancellation. |
| Full WebGPU validation | 210 tests in 41 suites passed. The expanded 214-test run had one timeout, described above. |
| Baked PBR WGSL | A production GPU test passed with pixels matching the equivalent stock material. |
| New WebGPU references | Five frames were rendered and reviewed. Pixel differences against Metal were 0/2/0/5/4, within the existing tolerance. |
| macOS / iPad Studio | Launch and actual PBR editor preview with connections were verified. Final Play and resource reload are pending. |
| WASM export | Build and resource serving were verified. Browser playback hangs. |
| macOS exported Player | Bare executable build and startup log were verified. Packaged `.app` and pixels are pending. |
| Performance / CI / Windows / Linux | Final results are pending. |

The PR description records the latest focused handoff checks.
Earlier detailed logs and screenshots are available only on the original computer
under ignored `.build-tools/shader-graph-evidence` and `.shader-graph-*.log`. The
reproduction steps work independently of those files. They are outside Git and CI.
Personal projects, workspace state, bookmarks, and build caches are outside the PR.
The original iPad Simulator recent projects list was restored from backup before handoff.

Vertex displacement, raw shader code nodes, subgraphs, postprocessing graphs,
and the browser graph editor are outside this version's acceptance criteria.
The tasks above cover the current scope.
