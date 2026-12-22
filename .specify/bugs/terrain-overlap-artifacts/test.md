# Bug Verification: Black terrain ridges at grazing angles

- **Slug**: terrain-overlap-artifacts
- **Tested**: 2026-12-12
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Checks Performed

| Check | Result | Notes |
| --- | --- | --- |
| Windows SAGA Vulkan, Play camera | Pass | A/B with the same project and executable. Replaced only `evaluateDirect` in the private application's shader resources. The two capture checks passed. |
| Windows SAGA Vulkan, Studio viewport | Pass | Inspected the corrected ridges at the editor fly camera with Height Generator open. |
| Package GPU suite in WSL Ubuntu with Swift 6.3.2 | Blocked | SwiftLint stopped the build on an existing file-length error in `AdaUIHotReloadPlugin.swift`. The golden-frame assertions did not run. |
| Changed-shader whitespace check | Pass | `git diff --check -- Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl`. |

## Capture Reproduction

The local evidence directory is `.build-tools/terrain-overlap-artifacts/`. It contains `repro-project.zip` with the scene, authored project sources, and the compiled terrain asset. Extract the archive into a disposable project directory. Open it with a private copy of Windows Studio build `88f2b8f9`. The fixture has one mesh, sun intensity 3, directional shadow maps disabled, and screen-space reflections disabled.

Call `editor.play.run_scenario` with an offscreen target, width and max dimension 1280, height 720, duration 2, and one capture step at 1.5 seconds. Use that frame as `before.png`. In separate fixture copies capture the same camera with albedo debug enabled as `albedo.png` and with sun intensity set to zero as `zero-sun.png`. Restore the original scene and recapture as `candidate.png` after applying the shader change. These four files must share the same camera and resolution. For the editor view, select Mesh Terrain, open the Terrain tools, and switch to Height Generator.

Run `python .specify/bugs/terrain-overlap-artifacts/check_ridge_capture.py .build-tools/terrain-overlap-artifacts` with Pillow 12.1 or later. This checks manual GPU captures and does not launch Studio itself.

## Results

- Red with the original frame as candidate reported `Direct sun missing at the ridge: restored 0/622 pixels`.
- Green and Refactor restored `622/622` pixels and passed the full-frame stability check.
- `studio-after.png` shows the corrected viewport.

## Residual Verification

The complete platform and golden-frame checks are pending. The editor screenshot and pixel test were performed on Windows Vulkan using a private Studio executable with the patched shader resources.
