# Studio shader authoring verification

## Host and renderer

Windows x64, Swift 6.3.1, NVIDIA RTX 4070, SAGA Vulkan. The local Swift toolchain differs from the 6.3.2 GPU reference environment. Logs below are relative to the worktree's ignored .build-tools directory.

- The WESL sprite CLI regression failed before adding support. After implementing the adapter and validating both layouts, the combined importer run passed 16 tests (py033.log). The verification used the actual debug AdaShaderGraphBaker.
- weslgpu.log and wesl-boundary.log cover sprite readback in both layouts, atlas edges, flips, fractional opacity, independent values, picking and related material regressions. The focused run passed 9 tests.
- Opened Assets/Effects/frost.wesl through the Windows Studio project tree at 1024 × 700. The active document remained Main.ascn. Activating Reimport created a new studioShaderDigest in the previously CLI-built asset. The initial text region was only 20 pixels high. The revised dock has an independent 312-point default and a flexible code region.
- The first integrated test run (studio33b.log) exposed a stale field writing to the replacement schema and Windows short temp path expansion for a new file. The fixes check the field identity and resolve parent paths before comparing descendants.

## Export and WebGPU

- Built the pinned Windows export tool and ran EditorShaderGraphExportTests with a local copy of ShaderGraphSmoke. Main.ascn used the WESL pair, Godot.ascn used Sprite Outline and Pixelate. The macOS and Web packaging test passed (export033.log). Decoding both exported scenes for each destination showed a nonempty canvasMaterial in AdaSprite.Sprite and postEffect in AdaRender.Camera. This exercises package generation without building either player executable.
- Separately exercised the existing CanvasDemo WASM export under Chrome WebGPU with three local fixture configurations using the same SAGA host. Captured each after at least 26 frames. The test intercepted the third sprite material request to supply the fresh frost.wesl bake and omitted the camera argument for that run. It did not rebuild the WASM player.
- [Sprite readback](web-sprite.png) shows Godot outline variants and the WESL frost shader. At (560,225) over white the RGB was (122,230,255), matching the 65% frost mix. [Grayscale](web-grayscale.png) differed from the CPU reference by at most 1/255 over 256 × 128 sampled texels. The button remained blue. [Pixelate](web-pixelate.png) preserved the HUD.
- Converted the AdaEngine DocC catalog under WSL using Swift 6.3.2 with local symbol graphs (doclin033.log). Confirmed the emitted pages for WESLShaders, GodotCanvasShaders and CameraPostEffects. Windows docc failed on invalid file names. Unrelated existing documentation warnings remain.

## Windows Studio controls

Opened the worktree-local ShaderPreview033 fixture through the built Windows editor with an active scene and used its UI automation nodes. At 1024 × 700, the revised panel measured 699 × 282, with the code area 699 × 216, target 126 × 26, Compile 64 × 28, Reimport 70 × 28 and Close 48 × 28. The scene stayed active and clean. Imported frost.wesl, grayscale.wesl, pixelate.gdshader, tint.gdshader and an unchanged sprite_outline.gdshader under the name outline.gdshader. All five produced the expected artifact extension and a Studio fingerprint. Reflected fields included width, color, inside, pattern for Outline and pixel_size, palette_steps, dither for Pixelate.

Two recovery checks exercised Reimport with a deliberately broken fragment and then a valid replacement shader that removed a closed scene's width override. Each retained the original artifact byte for byte and reported an error. Reopened and reimported the original after restoring each test fixture. The hidden native window returned a 1 × 1 camera screenshot, so this check establishes measured layout and action results only.

## Integration tests and review

The Windows Studio test executable passed all 15 selected cases (studio33k.log) including the four templates, rapid live edits, last-good recovery after an error, manual compile with Live off, switching during save, stale controls, conflict detection, typed overrides, WESL helper invalidation and camera serialization. A separate 28 tests for shader syntax and Shader Graph passed (extra033.log). The first offscreen SAGA Vulkan capture exposed low button contrast and a toolbar that required horizontal scrolling to save at 480 points.

The first independent review requested changes. The implementation now limits transient artifacts to the viewport load using a task-local value, exposes only committed parameters for editing, checks closed scene overrides, serializes explicit saves, protects the source while importing, routes helper diagnostics to the source editor and keeps the code view mounted when the dock is collapsed. Reimport of a detached shader can replace its previous Studio-owned target.

The second review found two remaining integration defects. Incremental entity replacement now resolves the current viewport preview. Confirmation checks the original documents, rescans users and saves affected scenes before publishing. The regression test resetRequiresTheReviewedSceneAndSavesItsChanges exercises closing the scene at confirmation and a successful reset. The desktop window also asks the shader session to resolve a pending edit before it accepts a native close.

## Rendered panel

SAGA Vulkan offscreen tests rendered the production AdaUI panel on Windows at scale 1. Inspected [English](panel-en-1024.png) and [Russian](panel-ru-1024.png) with automatic preview enabled. Inspected the compact error state with an unsaved change and automatic preview disabled in [English](panel-en-480.png) and [Russian](panel-ru-480.png). The 36-point toolbar uses one row of Material Symbols at both widths. These images use a copy of the test executable with isolated default preferences. The regular test executable also passed with enlarged code text. Code scrolls within its own area. The error content in this isolated layout test is seeded.

macOS Studio and Metal were unavailable. The offscreen checks do not establish pointer hover, focus return, the caret during typing, other display scales or full-scene live pixel changes in a visible editor window.

## Final checks

- The final migration verifies the open scene model and saved source against disk, stages all confirmed changes, checks again before writing and rolls back on conflict or publication failure. The added multiSceneResetRollsBackOnConflictOrPublishFailure test passed. Independent re-review found no unresolved P1 in those fixes.
- script/validate_gpu.sh completed on Windows with the native SAGA backend in 3,229.502 seconds of test time (gpu-033.log). Swift Testing reported 514 tests across 87 suites, including 485 passes and 29 distinct conditional skips. weslSpritePixels, both sprite smokes, the 3D GPU suite and Win32 presentation checks passed. The run started before the final editor-only changes.
- The final compact toolbar snapshot runs passed in both languages and sizes. Independent visual review confirmed visible glyphs and no toolbar clipping. The offline documentation generator and check verified 66 articles including the shader editor and Shader Graph guides.
- Remaining formal checks include the macOS and Metal matrix, a full interactive viewport check and complete contributor validation. No publication or CI result is implied.

## Compact toolbar revision

The user approved the single-row Material Symbols proposal in this session after reviewing [normal](compact-950.png) and [narrow](compact-480.png) previews. This changes presentation only. The existing Studio theme, shader formats, import transaction and preview behavior remain in place.

On Windows the first rendered compact toolbar (studio33j) showed fallback glyphs. A comparison of the icon literals with the bundled atlas registration found missing E2C4 and EA0B. The fix registers both, applies the Material font through the AdaUI environment and checks all eleven symbols in the snapshot test. The test also checks the action bounds, minimum desktop hit areas, order and vertical alignment at 480 and 1024 points. The status bar follows the caret even with no text selected. The live preview hint is cleared when toggling.

### Repository checks

- The full contributor run passed basic checks, Swift build, style lint, offline docs and runtime smoke. The full report is retained locally under .build-tools/review-before-icons033. The aggregate result is incomplete.
- The standalone Windows Swift test rerun with the GPU fixture flags unset passed 3,675 tests in 656 suites (engine-retry033.log). In the combined run, three optional GPU checks had shared a headless renderer. Dedicated GPU validation passed separately as documented above. The contributor GPU job exceeded its own timeout.
- The CLI unit tests passed on retry outside the nested Visual Studio shell (tools033-retry.log). The contributor editor workspace failed to check out long Kotlin paths in swift-acp. The separate Studio workspace built and ran the targeted tests.
- SwiftLint analysis processed zero files on this host. The platform matrix and dependency advisory report remain outstanding. Package.swift changes add local targets and source dependencies without adding an external package. This observation is not an advisory scan.

## Shader creation field

The initial Windows Vulkan render reproduced the light default background in idle, focused and empty states (snap033red.log, 3 failures at 0.961). The local Studio style now uses the elevated surface, themed border and focus outline. The existing theme supplies the white caret. The final regression checks sample background darkness, label or placeholder visibility and blue focus feedback. Both languages passed on Windows Vulkan (snap033en.log and snap033ru.log), alongside 15 selected Studio tests (field33final.log).

- English [idle](name-en-idle.png), [focused](name-en-focused.png), [empty](name-en-empty.png)
- Russian [idle](name-ru-idle.png), [focused](name-ru-focused.png), [empty](name-ru-empty.png)

The earlier interactive Windows run on Live Frost confirmed that editing the WESL source without saving replaced the flat cyan preview with a pink and cyan gradient in the scene. The updated creation field was verified offscreen. Other platforms remain unverified.
