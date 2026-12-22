# Tasks · Studio preview canvas
- [X] T001 [US1] Test the battle fixture in Tests/AdaScriptingTests/PreviewActionTests.swift. Add isolated actions and reset to AdaScriptPreviewSnapshot. Exercise rejection and rollback.
- [X] T002 [US2] Test transforms in EditorPreviewViewportTests. Integrate devices, zoom, panning and native input in EditorPreviewHostView and EditorPreviewViewport.
- [X] T003 [US3] Implement resize, expand and native detachment in EditorCenterWorkbench and EditorPreviewCanvas. Test lifecycle and persistence.
- [ ] T004 Localize controls and update NativeGameUI.md and Studio gameplay recipe navigation. Verify examples, visual states, contribution checks, convergence and independent review.

## Windows verification, 2026-12-18

- Native Studio, Vulkan, English chrome and Russian HUD on a separate copy of BuilderProject. At Fit 26% the damage button produced defeat. Detached at Fit 68%, restarted, selected Phone at Fit 74%, charged to victory, rotated to landscape and docked. Expanded to Fit 79% and restarted again. Scene and script hashes matched the original.
- After adding missing Material Symbols to the shared atlas, verified disabled Reset, rotation, device and dock icons. Dragged the divider from 26% to 43% Fit. Activated charge and detached to a victory frame. Refresh retained victory. After restoring foreground access, verified Reset and selected Wide screen by keyboard at 1920 x 810. A manual Tab check exposed a missing focus handoff. Added forward and backward traversal tests (including entry and exit) and fixed both. All six viewport checks and 166 focused engine tests passed after the change.
- Full engine run 3738 passed. Latest targeted rerun 18 passed including compound state initializers. Editor preview/layout tests 14 passed. Selected editor regression suites 29 passed with an isolated local Cloud endpoint for the signed-out settings fixture. Web frontend built, contract verified, 403 tests passed.
- Local logs under .build-tools/ui043-tests include all45.log, scope45.log, rerun47.log, rerun49.log, editor49.log, isolated49.log and node2.log. Independent review rechecked the state transfer, binding, document ownership and gesture fixes.
- T004 remains open for macOS, multi-DPI, complete localization and keyboard/visual coverage, and a passing full contribution report. Approved mockups are design references. Desktop capture lost foreground access on the final keyboard build, so the final keyboard retest used native test hosts.
