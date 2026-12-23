# Tasks: Progressive viewport
- [x] T001 [US1] Reproduce the import barrier with delayed real assets in EditorSceneAssetCacheTests and the presentation boundary in EditorScenePresentationTests.
- [x] T002 [US1] Create a lightweight hierarchy and pending guides in EditorSceneFileLoader, EditorSceneProgressiveLoad and EditorSceneViewportModel.
- [x] T003 [US2] Connect distinct completion events from EditorSceneAssetCache to bounded updates with cancellation and warning tests.
- [x] T004 [US3] Protect document edits through presentation in EditorViewModels, EditorSceneDocumentEditor, viewport editing, workbench and command paths.
- [x] T005 [US3] Render the bottom loading strip, localize both languages, restore toolbar help and test hover and layout in EditorSceneViewportView and EditorSceneToolbarButton.
- [x] T006 Update StudioSceneLoading.md, verify navigation, offline guides and DocC. Validate the example, timing and platform matrix.
- [x] T007 Converge, run contribution checks, independent Ada review and completion verification.

## Verification record

T001–T005. The delayed-import test exposed an empty map before the change. The new test suite covers stable placement identity, missing references, bounds, hidden entities, cancellation, stale presentations, document locks, pointer exit, hover changes and action updates under the pointer. The Windows Swift Testing runner compiled these files with the Editor package flags. All 21 selected checks passed, including a synthetic timing probe. SwiftLint reports zero violations in the 18 changed Swift files.

T006. The updated guide retains its Topics link. Verified 71 offline guides. Converted the AdaEngine, AdaScripting, AdaNavigation and AdaMultiplayer catalogs with Swift 6.3.2 DocC in Ubuntu using the Windows module symbol graphs. The combined archive passed the guide checker for 90 classifications, 83 topics and 28 Studio IDs.

On a synthetic scene with 2,871 placements and 177 small glTF files, first owner / first model / completion were 4.686 / 4.686 / 4.687 s on 5058610ed and 3.042 / 3.050 / 3.543 s after the change. Maximum polling gap was 343 / 323 ms. These are single-run headless observations, not GPU timings. The actual Valley.ascn headless benchmark loaded 2,871 authored entities, 3,231 runtime entities and 177 models in 19.635 s, with 375 ms maximum gap. The standalone benchmark did not register the project's crown.mist, crown.slot and crown.terrain components. No model import failures.

Windows SAGA Vulkan captured the AdaUI toolbar and status strip on an RTX 4070 in both languages at 210, 340 and 900 pixels. The second hovered control, count and lock are visible without overlap. The mounted editing viewport was also tested with all nine controls in both languages. Changing a command under a stationary pointer updates its tooltip. Updated the localized bones action to use themed foreground and selection colors.

A second headless run of Valley.ascn using AppWorlds observed all owners at 3.504 s, the first model at 3.571 s and the final installation at 19.587 s. Of 177 initial guides, 176 had bounds. Nine remained at 168/177. Actual Windows Vulkan frames captured in the mounted Studio viewport show the light and early bounds at 2/177, trees at 38/177, terrain at 64/177 and the statue with SpellCircle.glb loading at 168/177. The final frame restores the controls and exposes the warning. The capture run includes drawing and readback stalls and is unsuitable for performance comparison. Local evidence is under .build-tools/viewport (measure.log, mountfinal.log, capture.log, valley-frame-2.png through valley-frame-10.png). Cold vs warm GPU timing, touch, alternate desktop systems, keyboard focus and the full scaling matrix remain unverified.

T007. Local validation and independent review are tracked separately in the contribution report. Checking off an implementation step does not certify external checks or missing platform evidence.
