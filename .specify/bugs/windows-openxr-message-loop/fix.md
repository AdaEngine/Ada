# Restore the Windows OpenXR message loop

- **Slug** — windows-openxr-message-loop
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Keep the original main-actor package function in AdaPlatform alongside the new frame timer. The OpenXR host can still dispatch queued messages and exit on WM_QUIT. This does not change the default window loop or the frame timer.

## Validation

With the pinned Khronos SDK prepared by python Tools/OpenXR/sdk.py windows --download, set ADAENGINE_OPENXR=1 and build OpenXRRoom using swift build --product OpenXRRoom. The OpenXRHost Windows session loop calls the function in AdaPlatform.

See [test results](test.md) for reproduction. This fix does not change authoring, public API, scene formats or configuration.
