# Bug Verification: Terrain brush hover

- **Slug**: terrain-brush-hover
- **Tested**: 2026-12-24
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Checks performed
Windows Swift 6.3.1 focused builds using the existing Editor package compilation and link commands. The first incremental run used stale terrain objects and timed out in resource tests. Relinking with the affected dependencies rebuilt restored those tests.

| Check | Result | Evidence under .build-tools/terrain-hover |
|---|---|---|
| Current-frame and stationary hover | Red then green | red.log, red3.log, latest.log |
| Source viewport, mesh population, sculpt, source editing | 28 tests in 4 suites passed | regression.log |
| Existing surface drawing and cache checks | 48 segments on flat and noisy terrain, volume hit passed | regression.log |
| Windows release | Linked incremental Studio with staged resources | Studio/AdaEditor.exe, OpenStudio.cmd |
| Strict SwiftLint on six files | Failed with 56 findings | lint2.log |
| Live Windows Vulkan | Partial | wide-start-small.png shows initial Valley selection on a separate project. Permission review timed out twice on automated pointer input. No claim of live brush verification. |
| git diff --check on touched Swift files | Passed | CRLF normalization warning |

## Residual risks
The input and projection tests cover the reported latency and recovery behavior. Full live playback of the user's pointer path remains unverified. Keep open for native visual verification and full validation. No scene edits needed.
