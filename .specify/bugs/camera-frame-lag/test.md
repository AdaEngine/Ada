# Bug Verification: 3D camera frame consistency

- **Slug**: camera-frame-lag
- **Tested**: 2026-12-26
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The fixed-pose weapon stayed in place during the original jumping, turning and strafing reproduction. The camera, its view uniform and the geometry now agree after gameplay moves a root or a parent and changes the lens.

## Checks Performed

| Check | Command / Action | Result | Notes |
| --- | --- | --- | --- |
| Original reproduction | From the sibling ZergRush project, run `pwsh -NoProfile -File Checks/Camera.ps1 -Label proof10` | Pass | Windows x64, Vulkan, RTX 4070, release, 1440 × 810. Depth visualization isolates the weapon from the moving scene. |
| Second weapon | Repeat with `--heavy` | Pass | Weapon region coverage stayed between 59.775% and 60.038% |
| Fast selection | Repeat with `--fast` | Pass | 62.958% to 63.731%. The depth view alone cannot establish temporal reconstruction quality. |
| Fast color | Controlled turn in three shutter modes with temporal reconstruction from 1080 × 608 to 1440 × 810 | Pass | Median horizontal second differences on the fixed weapon and HUD varied less than 1% across shutter settings while moving scenery showed progressively stronger blur. |
| Regression | Run the three suites below with native Vulkan enabled. | Pass | A root, a moving parent and mixed 2D and 3D views reproduced the delayed update on the original code. |
| Graph isolation | Run the same suite with `Camera3DIsolationTests.swift` | Pass | The real Camera2D view stays unchanged while its pose moves and the 3D frustum follows the new pose. |
| Lint | `swiftlint lint --quiet --strict --config .swiftlint.yml` on all seven Swift files across the two fixes | Pass | No diagnostics |

## Output Excerpts

The focused native run used the same command before the repair, after the repair and after refactoring. Run in an x64 developer prompt with the environment used by the SAGA GPU tests.

```powershell
$env:ADAENGINE_VALIDATE_WGSL='1'
$env:ADAENGINE_GOLDEN_SAGA='1'
$env:ADAENGINE_SAGA_WINDOWLESS='1'
$env:ADAENGINE_SHADER_SOURCE_ROOT=$PWD.Path
swift test --package-path . --scratch-path .build-tools/contribution/swift-build --disable-automatic-resolution --jobs 2 --no-parallel --filter 'Render3DCameraEffectsTests|Camera3DFrameTests|SAGACommandCompletionTests'
```

The original run reported 14 expectation failures across camera matrices, frustum, first-frame motion and window scheduling. All 19 tests passed on the fix, including the first translated image and the first cut on the RTX 4070.

On the same six-second route, disable intentional weapon motion, discard the first 0.6 seconds and measure the fraction of samples with green depth codes 3 through 14. Reject sky pixels. The sampling area spans x 53.5% to 92% and y 58.5% to 85.1% of the game client. Use every third pixel on both axes.

| Version | Distinct images | Minimum | Median | Maximum |
| --- | ---: | ---: | ---: | ---: |
| Before | 368 | 0.23213 | 0.52463 | 0.95158 |
| After | 392 | 0.63371 | 0.63506 | 0.63641 |

The integration capture counts distinct client readbacks. It does not measure throughput. The Swift test also checks that the other render graph keeps its existing behavior.

## Residual Risks

The integration runs cover a Windows Vulkan desktop. Other backends and controllers writing transforms after transform propagation require separate checks. The first color validation used display-linked application pacing with immediate Vulkan presentation. The [uncapped player checks](../uncapped-window-history/test.md) cover the pipelined case.

## Recommendation

Keep the regression tests with the camera systems. Use a constant local pose for future alignment measurements so animation and recoil cannot mask stale views.
