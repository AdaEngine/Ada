# Bug Fix: Wait for an uncapped player's presentation slot

- **Slug**: uncapped-window-history
- **Fixed**: 2026-12-26
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

The game can finish updating a view faster than the Vulkan queue accepts presentations. When both slots were occupied, preparation produced no drawable. The next valid frame was then separated from its predecessor by an empty tick. This invalidated the previous view used by temporal reconstruction and motion blur.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaRender/RenderWorldPlugin.swift` | On Windows, wait for presentation capacity before acquiring a single unscoped primary SAGA window in uncapped mode. |
| `Tests/AdaRenderTests/SAGACommandCompletionTests.swift` | Run actual window preparation with a local render-world schedule, a SAGA swapchain and two held submissions. |
| `.github/workflows/contributor-validation.yml` | Exercise native Windows scheduling and camera extraction, with the corresponding camera and window tests on macOS. |

Reuse the asynchronous wait in `SAGAWindow`. It returns immediately when one slot is free. If both slots are occupied, completion of the older presentation or retirement of the window wakes the waiter. The existing acquisition path still handles a retired window or any other unavailable drawable. No new thread, fixed frame rate, GPU fence, swapchain setting or history override is involved.

## Tests Added or Updated

The seven cases of `prepareBackpressuresOnlyAnUncappedPlayer` exercise the Windows scheduler. For a single uncapped primary window, release the older presentation and verify that the next drawable is acquired while one presentation is outstanding. In the retirement case, retire the window while the scheduler waits and verify that it wakes without acquiring. Synchronized, synchronized-latest, non-primary, multiple and scoped windows must finish preparation without waiting for a slot. The held backend has a finite timeout.

The retry fixture now waits only on the first two submissions. A third submission cannot consume the second completion again. Check the backend error log after the last drain, including any retry.

## Local Verification

See [test.md](./test.md) for reproduction and results.

## Deviations from Assessment

None. The change is internal and preserves public APIs, the macOS acquisition path and temporal resets on real cuts.

## Follow-ups

Keep explicit tests for scoped and multiple windows when changing presentation policy. Their redraw requests must stay independent.
