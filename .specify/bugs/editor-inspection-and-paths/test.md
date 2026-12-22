# Editor component inspection and project paths verification

- Tested: 2026-12-11
- Result: verified

The complete macOS Editor suite passed 1,993 tests across 356 suites. It exercised the live component schemas, CLI project command search, archives, session snapshots, starter rigs, native Studio plugins, resumable downloads, Foldable and Designer controls, Inspector fields, and interactive Preview. The run completed without a process crash.

The complete AdaEngine suite passed 3,659 tests across 653 suites after the ViewTree change. The focused AdaUI and SceneView regression run also passed 66 tests across six suites. AdaMCP passed all 51 tests across 10 suites with its opt-in performance case skipped. The tested AdaMCP commit is a parent of the merge commit for AdaMCP PR 3.

WebUI passed 305 tests. The WebUI build, localization and offline documentation checks passed. The available Python checks from the macOS publication plan passed, including Windows staging. Staging the pinned AdaMCP checkout preserved the upstream component-inspection file byte for byte while applying the other Windows compatibility steps. Native Windows execution remains covered by the hosted checks.

This report verifies the Editor defect and does not attest to the separate Metal and SwiftLint analyzer publication checks.
