# Bug Verification: Uncapped window history

- **Slug**: uncapped-window-history
- **Tested**: 2026-12-26
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

An uncapped game skipped the camera when two presentations were pending. The scheduler now uses the first released slot during that same preparation. A retired window also wakes the waiter. Five other scheduling cases continue to return without waiting.

## Checks Performed

| Check | Command / Action | Result |
| --- | --- | --- |
| Regression | Run the [native regression suites](../camera-frame-lag/test.md) with two held presentations. | On the original code the player and retirement cases failed. All seven window cases passed after the repair. |
| Lint | `swiftlint lint --quiet --strict --config .swiftlint.yml Sources/AdaRender/RenderWorldPlugin.swift Tests/AdaRenderTests/SAGACommandCompletionTests.swift` | No diagnostics |
| Windows scene | Run Zerg Rush `Checks/optics.py` during the same programmed turn at three shutter angles. Compare moving and stationary image regions after warmup. | The moving scene became progressively softer and the HUD and weapon retained their detail. |

## Output Excerpts

On Windows with Vulkan the original player regression produced `Expectation failed: (acquired → false) == ((schedule == .player) → true)`. The original retirement case also returned before retirement. The test only releases the second presentation after checking the new drawable and the remaining outstanding presentation.

The following internal release comparison uses a fixed angular step per update. The first run used application pacing with the render pipeline ahead of the window. The diagnostic build instead waited at acquisition. Both used the same route. Count final color submissions after the 12 warmup frames and exclude the terminating update. This counts work with a valid target, independent of how many frames the desktop displays.

| Shutter | Original updates / color frames | With acquisition pacing | Original moving region | Paced moving region |
| --- | ---: | ---: | ---: | ---: |
| Off | 946 / 473 | 1103 / 1103 | 7.3044 | 7.2903 |
| Light | 839 / 420 | 959 / 959 | 7.3047 | 2.4562 |
| Strong | 841 / 421 | 950 / 950 | 7.3168 | 2.0617 |

The region value is the median across distinct readbacks of the mean absolute second horizontal difference in the green channel. Smaller values indicate less high-frequency contrast during motion. In the paced run the weapon ranged from 4.7104 to 4.7290 and the HUD from 14.3687 to 14.4090.

The subsequent release check captured 4,860 full-resolution scene updates and 4,619 updates with temporal scaling. Each had one color submission after warmup. At 1440 × 810 the moving region measured 7.2987, 2.4612 and 2.0584 in the three shutter modes. At 1080 × 608 scaled to the same output it measured 6.0998, 3.3250 and 2.0040. Across both runs the fixed weapon and HUD varied less than 1% within each resolution.

## Residual Risks

Real scene checks use Windows x64 on an RTX 4070. A lost surface or a genuine camera cut can still reset history as intended. A full single-window queue now limits render throughput until one presentation completes. The other window modes retain their existing policy.

## Recommendation

Keep the held-submission test alongside the existing queue tests and compare both moving and stationary regions in future rendering checks.
