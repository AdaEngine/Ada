# Analysis · Native AdaScript views

| ID | Category | Severity | Evidence | Resolution |
|---|---|---|---|---|
| A1 | Compatibility | Advisory | spec FR-01, plan 1, tasks T001–T002 and T008 | Keep parser discovery separate from public activation under ADR-0016. |
| A2 | Lifecycle | Advisory | spec SC-03, plan 3, tasks T004–T005 | Check snapshots by generation and key before layout. |

FR-01–02 map to T001–002, FR-03 to T004, FR-04 to T005, FR-05 to T003 and T007, FR-06 to T006, FR-07 to T007. Stories 1–3 are exercised by SC-01–04 and T008. Both checklists cover scope, identity and host verification. T008–009 cover articles, examples, validation and review. No blocking contract or constitution conflicts.

## Verification on Windows

- Compiler and host tests cover generic containers, typed slots, modifier order, invalid inputs, keyed lists, nested bindings and Swift-to-script composition. NativeDialogTests exercises header, parameterized row and footer. NativeViewWorldTests observes a declared component and an updated resource in a real world.
- NativeViewSessionTests scrolled a 10,000-row list, replaced its source, reversed its data and verified visible labels and retired callbacks. Failed reloads preserve the original frame, values and context generation. The initial visible probe is 1280 by 720 when a render device is available. Offscreen rows may first report errors when displayed.
- In the Windows Vulkan build of Ada Studio, opening Sources/Game.ada showed the static HUD. Refresh restored both Cyrillic labels, two buttons, a 200-pixel green bar and a 70-pixel orange bar. The separate Play window showed defeat after damage, victory after charging and the initial frame after each restart. The 17 editor tests cover language diagnostics, unsaved buffers and scene snapshots. The sample passed strict CLI validation.
- Chrome/WebGPU ran the local Studio Preview loader and player on separate origins. An invalid control and an invalid stateful child preserved the previous frame. Corrected source updated health in Preview. Play supported damage and restart. Additional tests embedded a document in a script and a script in a document. The standalone export used a project font with mouse, emulated touch and keyboard. The fixtures and captured frames are under .build-tools/ui043-tests in this checkout. The hosted service and original game were untouched.
- The previous Windows failure in textEditor_supportsCopyPasteAndTabInsertion reproduced under clipboard contention. The same clipboard generation can now be read during contention. A different sequence discards the cached value. The original test is unchanged.
- The offline catalog contains 69 verified guides. Standalone DocC conversion emitted the NativeGameUI article. Full symbol graph generation hit a Windows Swift assertion. macOS validation is unavailable here.

## Convergence

- 164 focused Windows tests passed. A game panel kept the same focused button after two title changes. Replacing the named handler after linking did not change the linked callback. The linker resolves factories, modifiers and parameter order when compiling the render closures. A missing stack or modifier failed before mounting with a reduced registry. There is no separate per-lookup telemetry counter.
- The mixed list test verified forward and reverse order of two decorated Text children within a section. A 10,000-row list retained correct item labels through rapid jumps, reversal and source replacement. The test rejected callbacks from retired rows.
- A file watcher cannot add or remove scheduler reads. Both the current and candidate generation are checked. The gameplay plugin stages a replacement with an exclusive world snapshot. A failed candidate leaves the old context revision unchanged.
- UI routing retained independent gamepad taps and releases across frames and ignored noise inside the dead zone. Seven Vulkan tests passed including captures from both camera projections. Independent review confirmed the fixes for analog direction, release-only frames and removing the last resource.
- The full Windows test run before the last two review fixes passed all 3,731 tests including clipboard copy and paste.

## Remaining verification

Built-in signatures are shared with the language service. Additional Swift exports depend on the target registry. Legacy class entry points stay disabled. Final contribution gates and independent review remain separate from this task coverage analysis.

- **Result**: ready
