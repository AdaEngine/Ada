# Restore the Windows OpenXR message loop verification

- **Slug** — windows-openxr-message-loop
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

With the pinned Khronos SDK prepared by python Tools/OpenXR/sdk.py windows --download, set ADAENGINE_OPENXR=1 and build OpenXRRoom using swift build --product OpenXRRoom. The OpenXRHost Windows session loop calls the function in AdaPlatform.

## Checks performed

Windows x86_64, Swift 6.3.1, debug build. Leave ADAENGINE_OPENXR=1 set for this test command.

~~~sh
swift test --no-parallel --filter 'OpenXRTests'
~~~

The original module failed to type-check a package client calling pumpWindowsMessages. The rebuilt module passed the same check. The OpenXRRoom product linked and 16 existing tests passed. This is a compilation repair, so the failing compiler diagnostic was recorded separately from behavioral tests. No headset session was exercised.
