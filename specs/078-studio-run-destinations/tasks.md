# Tasks — Run Destination across Studio

- [x] T001 Register exact production and test paths plus the four guide sources. Record the approved design and analysis.
- [ ] T002 [US1] Capture native picker regression with Android rows available from the local selection in `Editor/Tests/AdaEditorTests/EditorTopToolbarTests.swift`. Run the focused Red command.
- [x] T003 [US1] Generalize desktop menu and provider discovery using `EditorToolbarRegions.swift`, `EditorAppleDestinationMenu.swift`, `EditorTopToolbar.swift`, `EditorView.swift`, and the Android/Apple tooling entry points.
- [x] T004 [US3] Enforce stable selection, compatible destination defaults, busy and disconnected behavior in `SwiftTooling.swift` and the owning EditorViewModel extensions. Run focused Green and Refactor checks and add coverage for failure paths.
- [ ] T005 [US2] Connect full iPad embedded Play and expose local mobile choices from the existing `UI/Mobile` workspace. Verify visionOS and existing AdaPlayer behavior.
- [ ] T006 [US2] Exercise the React browser picker with a DOM test and add the local picker to `Editor/WebUI/src/app.jsx` and the legacy `AdaEditorWeb.swift` toolbar. Verify existing Play and Stop.
- [x] T007 Complete native and browser English and Russian strings and relevant offline/public Studio guides. Verify localization, DocC links and offline catalog freshness.
- [ ] T008 Exercise each supported installed/staged runtime and configured device route per the approved acceptance matrix. Capture rendered states and record blocked environments.
- [ ] T009 Converge the implementation against the approved spec, run the contributor Review checks, obtain independent Ada review, and verify Done when all required evidence is available.

## Verification status

- Windows Studio built with Swift 6.3.1 and MSVC 14.44. The complete staged package passed its startup checks in a clean environment. The focused Windows run passed with 55 tests in five suites, including the mounted picker, Windows platform-preference preservation, and stable Android emulator identity. The real Android deployment test was skipped.
- The staged Windows app initialized the Vulkan renderer. Its local UI automation did not return the workbench tree, so interactive Windows package Play and Stop still need evidence.
- The React picker passed its mounted interaction and localization checks. The opened Russian picker was rendered in Chrome. The full Web build reports a stale native agent contract for an unrelated component already modified in the worktree.
- Native and Web localization checks, DocC guide validation, and offline catalog freshness all passed. Swift syntax was checked for the affected platform branches. Linux runtime validation requires Swift 6.3.2 and Go in the local Ubuntu environment.
- The browser behavior was reproduced before implementation and rerun after implementation and test formatting. The native Red run was blocked by dependency resolution at the time. Cross-platform installed runtime, device and simulator evidence remains open. The independent reviewer confirmed the corrected code paths and did not approve the incomplete platform matrix.
