# Validation of AdaScript conditional compilation

The approved [specification](spec.md) has SHA-256 `0a10339ad5599adc5b7ff2e6f1021d3edc29e777597d175c509e227ffc3aad28`. The work remains under review. Follow the [quickstart](quickstart.md) for a focused rerun.

## Scope and reproducibility

The main checkout also contains changes to dependency resolution, Studio system plugins and script lifetimes. An isolated contributor workspace preserves the starting source tree and records the exact task paths. Separate Windows packages test integration with the later changes. The working generator applies the adjacent contracts and lifetime preparation to the selected sources using the current build context. The isolated generator starts from the earlier contract path. The shared SwiftPM build directory was left intact. Results from overlapping suites below are independent runs and must not be added together.

## Behavioral evidence

| Scenario | Failure observed first | Result after the change |
| --- | --- | --- |
| SC-001, SC-005 | A disabled import was resolved and a disabled static member changed backend choice. | Compiler tests cover nested groups, imports, attributes, tests, schemas, strict and dynamic analysis, diagnostics, UTF-16 columns, CRLF and nesting limits. The isolated compiler run passed all 121 tests across 23 suites with the real package generator and native Gravity tool present. |
| SC-001, SC-006 | The package generator retained inactive source and ignored project defaults. | A SwiftPM consumer reused one build directory for Debug, Release, Release without `DEMO` and Debug. The debug marker occurred once in the Debug binary and zero times in Release. The flag fallback appeared in the second Release binary. |
| SC-002, SC-004 | Web export copied inactive scripts into resources. | The Windows CLI and the Web packager were exercised with selected targets. A fresh Swift WASI player served over HTTP executed the active Web and engine checks. Scanning 375 files found the selected marker twice and zero occurrences of the debug, wrong-platform or old-engine markers. A template with no engine identity warned and ran the fallback. |
| SC-003 | Tool discovery, commands and generation disagreed with the Studio host. | Tool, command and generator tests used absent, older, equal and newer releases, including 2.10. A verified package used the inspecting Studio's release. Gameplay and game tests rejected Studio context. |
| SC-004, SC-008 | Guards did not validate resolved uses or stop indirect calls. | Tests exercise free functions, selective and namespace imports, aliases, typed methods, early returns, disjunctions and stronger callers. A real compiled C module used injected iOS 26 and 27 facts. Unavailable direct exports and indirect VM calls left counters unchanged. |
| SC-007 | The transfer selected code on its sender and lost relative import paths. | A locked library retained its pin across configuration changes. Controlled iOS and Android recipients selected different code. The same 484-byte transfer returned 41 on Linux and 271 in the Gravity VM on an Android API 35 x86_64 emulator. |
| SC-009 | Resolved deprecations and availability errors were absent or pointed at the wrong token. | Studio and CLI tests verify one warning at the use, migration text, blocking availability errors, inactive uses and unrelated methods. Editor and Web tests cover unsaved drafts and changing only the build settings. |

A mixed condition such as `flag or true && #available(AdaEngine, 2.1, *)` let the analyzer assume the version check had passed even when `flag` bypassed it. Five failing assertions covered permissive and overly strict cases. The analyzer now honors the runtime's `and`, `or` and `not` operators alongside their symbolic equivalents. Repeating the test through a fresh WASI player in Chrome rejected the bypass, accepted `flag and #available(AdaEngine, 2.1, *)` and kept the correct location for the deprecation warning. The compile-time directive grammar is unchanged.

A standalone Web packaging test originally produced output for a reserved flag on an inactive build, repeated target IDs and an absent selection. All three inputs now fail before the destination is created. Both the project file and its source stay byte-for-byte unchanged.

A runnable example was validated and packaged in Debug and Release. In Chrome, both exports printed `DEMO_ENABLED`, `Web`, `Legacy engine`, `RUNNING_IN_BROWSER` and `GAME_CONTEXT`. Only Debug printed `DEBUG_ONLY_TRACE`. A scan found the marker in its debug source and nowhere in Release. The Web Player fetched the project mixer. Its additional lookup under the host asset root returned HTTP 404. Both configurations reached the scene and executed the startup system.

A standalone Studio CLI validated a single project in Debug, Web Release, Android Release, macOS Release, Debug again and iOS Release. Each successful validation produced one migration warning at line 21, column 12. Weakening an engine guard from 2.1 to 2.0 produced an error at line 20, column 47 and exit status 3. The destination switches used the compiler on Windows.

The focused Windows engine run covered 47 tests in six suites. Two generator checks run separately when that executable is installed. The focused Studio run covered 27 tests, including two optional skips for panel and signed-worker fixtures. The compiler tooling package passed 56 tests in seven suites. These runs include actual generated sources and language-service lookups. Seven SDK staging tests passed. The staged SDK and player use the engine version independently from Studio. No package dependency or target dependency changed in the two SwiftPM manifest dumps.

## Regressions covered during review

| Check | Observation and verification |
| --- | --- |
| T021, typed receivers | Reassigning an explicitly typed receiver or grouping it in parentheses lost the method's requirements. Uses retain their type after a compatible write. Assigning a different class in dynamic code does not transfer the previous declaration's warning. |
| T022, actual cross-build | A Linux to WASI SwiftPM build emitted the host branch. Repeating the build for Web and for Android emitted only the respective destination branch. The generated Swift code checks that the consuming target matches. A Windows fixture reused one cache across four builds. In each executable exactly one of the three expected markers occurred once. |
| T023, editor drafts | Web target changes now update the entry, plugins, contracts, typing and flags as a unit. The browser bridge selected `game.device` then `game.local`, rejected a reserved flag, resolved the active symbol and reported a use-site warning. |
| T024, missing imports | An active missing import reached generated Swift and a Web export. Both fail before replacing output. The CLI reports `./Missing.ada` at line 2, column 25, and the same missing import inside an inactive branch succeeds. |
| T025, interpolation | A CLI fixture with an emoji before the interpolated expression reports one error for the unguarded new call or one warning for the legacy call at line 25, UTF-16 column 18. The guarded version, an interpolated predicate and escaped text validate without a finding. VM tests exercise both sides of the threshold. |
| T026, UI previews | The initial view load and unsaved buffers now agree on project membership. Startup actions check availability before changing the isolated model. The action and view suites passed 28 tests. |
| T027, Mirror | A sender cannot use its own SDK or minimum OS to certify an unconditional availability use. Shared invalid types, imports and Studio-only calls are checked before transfer. The receiver checks the full selected program. The combined preview, project and transfer run passed 24 tests after seven failing assertions. |
| T028, native export | Gravity AOT rejected the example's interpreter-only `print`. The regression test failed on direct and stored references before the fix. All five native source tests passed after the change, including the release case with the helper stripped and the cases where authored names shadow the standard function. |
| T029, matching Apple destination | Passing only `--platform iOS` made the generator lose the active iPad target's minimum. The rebuilt generator now emits the same iOS 18 branch in either invocation. The test also covers an explicit minimum of 19 and checks that a different destination still uses its own branch. |
| T030, shared bindings | Adding a deferred iOS branch in another file masked four shared import errors. Stable missing and private exports, unknown namespace members and repeated aliases now fail on the sender. A real device-dependent export may still be resolved on the receiver. |
| T031, reassigned receivers | The index now keeps an earlier typed use before a later write in the same straight-line function body. Tests cover a local initializer, parameter references, a reassigned value copied into another parameter, and conservative behavior inside a closure or loop. |

## Documentation and coverage limits

The DocC guides, navigation, offline catalog and executable examples were checked. DocC processed the AdaEngine and AdaScripting catalogs with extracted symbol graphs in Linux. The builds produced 676 AdaEngine and 574 AdaScripting pages. The AdaEngine catalog reported 39 warnings outside the new guide. AdaScripting produced no diagnostics. Both navigation checks passed. The initial catalog check covered 78 offline guides. The latest shared workspace check covered 79, after a new unrelated guide was added.

Linux Debug and Release each passed all 159 compiler, native code, package generator and language-service tests using the bundled Gravity compiler built from source. The generated C harness links libm on Linux. The Windows tests use Swift 6.3.1. Linux and WASI used Swift 6.3.2 and the Android SDK used Swift 6.4.0. Apple target identities and deployment floors were exercised with controlled inputs. This host has no Xcode, Apple runtime or simulator.

## Wider integration runs

The WebUI suite passed all 531 tests in the working checkout before the last compiler review fixes. The WebUI build and the localization check of 1,193 messages passed. The final isolated Studio build regenerated the contract and passed all 531 WebUI tests again. The native contract exporter verified 18 components and 147 input bindings, with 44 API types in the working checkout and 34 in the isolated checkout.

The isolated Windows Studio run covered 226 tests in 37 suites with five optional skips. The first run used a newer Gravity executable from the shared checkout and reported an incompatible native ABI. Rebuilding the executable from the same isolated sources with `script/ensure_windows_export_tools.py` resolved the mismatch. The corresponding engine selection ran 497 tests in 102 suites with one failure in `AdaScriptStandardLibraryTests`. The control run on the original sources reproduced it.

SwiftLint compared 115 affected Swift files with their starting versions using identical line endings in each pair. An earlier LF check found 210 prior warnings and 203 current warnings. The final comparison using the working tree's line endings found 327 prior warnings and 318 current warnings. It reported no new findings on the changed lines. Seven additional integration files had nine existing warnings in both versions. The repository's strict profile still counts existing findings.

## Current Windows and Android runs

The working-checkout engine run passed 90 tests across 12 suites. The focused Studio tool run completed 35 tests across five suites with two optional skips. These runs include the active runtime, real Studio tool discovery, project and transfer selection, and source diagnostics. After the review fixes, the companion compiler package built from the working checkout passed 143 tests across 25 suites, and the standalone Studio diagnostics, previews, Mirror and language-server run passed all 36 tests across four suites.

The Android Release fixture exported a signed x86_64 APK. The manifest selected the native backend. A scan found the Android compile-time branch and the strings for the runtime Android check, the custom flag and the gameplay fallback inside the native library. Neither the debug helper name nor its marker appeared in the APK or prepared script sources. The build installed and started on a separate API 35 emulator. The app log confirmed that the native AdaScript module linked.

The Android Debug fixture also exported a signed x86_64 APK. It uses the interpreter because the active trace calls the global `print`. The same test emulator installed and launched it. The app log confirmed that the interpreted AdaScript module loaded.

The paired Android Debug and Release exports use the same source hash. The Debug APK contains 144 files, including its interpreted module with both trace markers. The Release APK contains 143 files. Its native module retains the Android branch and its runtime marker, the custom flag and the gameplay fallback. Both trace markers are absent from the whole Release APK and the prepared script sources. Both APKs installed on the API 35 test emulator and each app confirmed its expected backend through its own process log.

The isolated language-server test initially produced a spurious missing import under the Windows short-name temporary path. A separately validated absolute library path and the workspace URI addressed the same file with different strings. Keeping the workspace spelling for buffer lookup after physical containment validation resolved it. All 12 import diagnostics tests passed under the default Windows temporary path.

## Review status

The required contribution review profile remains blocked on the Apple platform matrix and GitHub dependency review. The dependency check needs revision metadata from hosted CI. The SwiftPM manifest comparison found no added package dependencies. The supplemental strict lint reports existing findings. Windows SwiftLint analysis did not process the Swift sources through the standard compiler-log adapter.

The latest supplemental Windows engine suite ran 3,883 tests across 692 suites. Its only failure was the previously reproduced log grouping assertion in `AdaScriptStandardLibraryTests.swift:78`.

The workspace includes a parallel change to tool approval that now schedules an asynchronous task. Two permission dialog tests check the result immediately after a simulated tap and fail in that combined build. Windows and Linux integration logs and the exact list of edited paths are kept in the local task evidence under `.build-tools/095-runner/evidence/`. The isolated workspace records task-owned changes separately from later integration edits. The broad engine run encountered an assertion about a missing `TransformSystem` in the concurrent lifetime tests. A follow-up run excluding that suite found failures in standard-library log grouping and a native Swift interface fixture. The configured post-update dependency on `TransformSystem` is also present at the starting revision. The log failure also occurs on the starting sources. The interface failure persists with the new condition globals removed from its adapter.
