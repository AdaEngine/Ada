# Verification of the lifetime contracts

[Approved design](spec.md) · [Plan](plan.md) · [Benchmark](comparison.md) · [User guide](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLifetimeContracts.md)

The approved document has SHA-256 `345103de555dd4d0b33cf146eedda9f0ad6f97ee865c4a02719e8c070e26031b`. The user approved it at 2026-12-31 12:45:59 UTC and asked for the baseline, implementation and comparison in that order. The [baseline](baseline.md) closed at 13:30:19 UTC. The [comparison](comparison.md) records the first regression and the follow-up.

## Scope of the evidence

The original tree had unrelated work in progress. The benchmark and contribution runner use an isolated checkout at `.build-tools/097-lifetime-work`. The old manifest tracks the actual source contents, including local edits. New measurements use the same starting point plus the registered implementation changes. The main workspace retains concurrent changes including project configuration and package resolution. Its SwiftPM checks exercise the integrated tree. Local logs and binaries are under `.build-tools/lifetime097-tools` unless another directory is given. The contribution runner stores TDD and review evidence under `.build-tools/contribution/tasks/097-adascript-lifetime-contracts` in the isolated checkout.

## Behavior

| Coverage | Executed evidence |
| --- | --- |
| SC-001 and SC-002 | `AdaScriptLifetimeTests` checks syntax, declaration sites, malformed inputs, helper calls, captures, mutation, imports and aliases under dynamic and strict typing and all three policies. `AdaScriptLifetimeRuntimeTests` drives real bytecode and compiles the emitted C. Its callback tests include zero calls, forwarding, nested receiver access, multiple arguments and an explicit suspension. |
| SC-003 | `WorldFrameTests` and `SceneLifetimeTests` cover ownership and scene installation. `AdaScriptLifetimeHostTests` uses the real plugin entry points, generated native fixture, scheduler and scene navigator. The trace includes zero, one, multiple and eight physics ticks, two worlds sharing a module, reload, removal, command rollback, retry and scene retirement. |
| SC-004 and SC-005 | `script/check_adascript_lifetime_memory.py` drives VM collection pressure, regional allocation, exact budgets, failed growth, stale identities, retirement, early exits and host teardown. The C stress workload differs from the gameplay benchmark. Its independent checksum is 8,080,000. |
| SC-006 | The [paired tables](comparison.md) separate compatibility, adoption and total change. Only the Windows runner uses the frozen inputs and matched timing protocol. |
| SC-007 | The [guide](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLifetimeContracts.md) is linked from Essentials, five related articles and Studio's offline catalog. The guide's callback, ECS example and scalar repair ran in `AdaScriptTest`. A retained loan failed with `lifetime.escape`. |

## Failures found during development

- The initial VM under collection pressure could lose a closure between creation and assignment in a module initializer. The uncounted receiver register placed the next temporary outside the GC root window. The IR now includes that register. A separate AddressSanitizer run completed 100 repetitions at an allocation budget of two and returned 220.
- The first timed native record and pair variants were slower. The follow-up resolves statically known regional field offsets at compile time. It keeps runtime bounds, generation and storage checks. The native packer consumes validated field values without an extra managed copy. Scalar arithmetic and value copying use short inline paths. The original measurements remain available.
- The compiler now validates writes after switch labels and optional statement separators, receiver-qualified and parenthesized stores, integer indices, and suspension during a synchronous call. The native callback keeps its lexical receiver. Completed call temporaries are retired before suspending a task.
- Studio initially reduced a precise contract finding to a project error. The CLI now reports the category and original location. The export test verifies that rejecting an invalid loan preserves the last usable output.

## Follow-up verification

The first two-world assertion advanced twice before cancellation. A native task could already finish its next-frame wait by then. Moving cancellation before the second update reproduced both errors on the original code. Replacing one scene cancelled the other world's task. Removing a world failed to cancel its own task. After grouping pending work by owner, both VM and AOT pass all four cases. The surviving world reports 12 and the retired one reports 0. Checks cover both reattachment and scene replacement.

The standalone VM test uses an emoji before the failing allocation and requires the original UTF-16 interval in both debug and release bytecode. The host checks independently locate the list creation and empty pop in `Lifetime.ada`. The native system now prints the actual error detail, including the authored declaration, without Swift enum reflection or escaped quotes. The candidate build in `.build-tools/lifetime097-ABC-2` predates this formatting fix. Neither it nor the later compilation in `.build-tools/lifetime097-ABC-final` was used for timing. The latter predates the fix for stale host temporaries. The final timed contribution is `.build-tools/lifetime097-ABC-3`.

The preliminary review also identified four cases that the initial optimization did not cover. The native packer now computes the field index before forming a pointer. Stored initializers undergo reference analysis. A branch that could mix managed and regional record storage is rejected before lowering to a fixed offset. The checker visits repeat bodies and parenthesis-free loops, and prevents direct script calls to query iterator methods in checked modules. The bridge still reuses row wrappers during a traversal. The no-escape guarantee at that boundary depends on checked script flow. Retaining a raw bridge object from host code across a cursor advance is outside this evidence.

| Target | Evidence for the follow-up |
| --- | --- |
| Windows x64 | `final-memory3.log` records VM and native AddressSanitizer runs. Each completed 10,000 frames and 100 changes. VM peak live storage was 464 B and AOT 432 B. Each retained 4,640 B for reuse and released all storage and roots on teardown. |
| Linux x86_64 via WSL | Swift 6.3.2 passed all 20 compiler and 12 runtime tests. Both AddressSanitizer runs produced the same checksum and storage figures as Windows. The linker logged local ASan symbol export warnings. See `linux-core.log`, `linux-runtime.log` and `linux-memory.log`. |
| Android API 35 x86_64 | NDK r28c compiled the stress programs with standard headers and no forced platform include. The separate VM and native executables ran on the test emulator, matched the ASan workload totals and left zero roots. The previously exported game C fixture also returned 75. See `android/device-results.log`. |
| WebAssembly | Edge executed the wasm32 storage test. It completed 10,000 frames and 100 changes with no growth in linear memory. This measures the test's bounded storage behavior, separate from the earlier game launch. |

## Player checks and limits

Earlier end-to-end checks exercised the Studio export while the final source-location and task fixes were still in progress. They establish the player and toolchain paths for that build only.

- Windows exported AOT code compiled with Clang and executed three frames. The score was 10, bonus 15 and sum 75. ABI 4 and contract version 1 were present and no regional storage remained.
- The Web release player linked a native module under WebAssembly. A headless Edge run observed game readiness and 120 animation frames in a WebGPU canvas. See `web-smoke.json`.
- An Android x86_64 release APK ran on a dedicated API 35 emulator. The first launch after an incremental installation produced an input-focus timeout after 5,019 ms. The frame loop started shortly afterwards. The same APK launched after a full installation and the eight-second observation had no crash or timeout. This does not isolate a cause or establish that cold starts are consistently reliable. See `android/player.log` and `android/full-install.log`.
- Apple host and iOS checks remain unavailable on this Windows machine. The simulator tool could not launch `xcrun`. No Apple timing or player claim follows from the Windows, Linux, Android or browser runs.

## Integrated checks

- The Windows Studio run `swift-studio-full.log` passed nine tests across three suites including Play, CLI diagnostics and the native exporter. The new export ran three frames with a total score of 75 and released its storage. The Language Core and server checks passed 64 tests. The generator test passed. `script/generate_adascript_aot_fixtures.py --check` verified all seven standalone modules.
- The first wider Windows run found a regression in three existing native async tests. At suspension the scan tried to validate every previous host register, including a dead token from a prior resumption. It now rejects regional values and callbacks anywhere in the suspended graph, preserves the existing non-sendable check and validates host generations when a token is used. A focused test reproduced exit status 37 before the change and passed afterwards. The final rerun is recorded below.
- The scoped Python style and analysis checks passed. SwiftLint found warnings in existing sources, including multiline argument style. The 46-file production source check has 149 warnings and no errors. Swift macro builds sometimes logged JSON decoding diagnostics. Test counts here come from completed runs.

### Final reruns

The final integrated Windows selection passed 68 tests across eight suites, including the native async adapter and scheduler cases. The four owning targets ran 947 tests across 188 suites with 945 passing. Two expectations also failed in separate baseline probes linked to the frozen A0 objects.

- `Tests/AdaScriptingTests/AdaScriptStandardLibraryTests.swift:78` expects a single combined log entry. The old implementation calls `System.put` for each argument. The A0 probe emitted two messages, with lengths 9 and 17. See `logprobe-old.c` and `logprobe-old.gravity`.
- `Tests/AdaScriptingTests/SystemPluginRuntimeTests.swift:78` expects construction of a tool with an undeclared network permission to throw. A probe used the test's own class, method declarations and factory against A0. The constructor accepted the declaration. No plugin operation was performed by the probe. See `schema-probe/Probe.swift` and `schema-probe/run.log`.

Neither expectation was changed. Raw test reports are `swift-root-confirmed.log`, `raw-owners-confirmed.log`, `swift-studio-full.log`, `lang-main-all.log` and `lang-main-Generator.log`. The final compiler input check matched all 1,069 files to the contribution tree. All 1,442 linked dependency hashes matched A0. The only production input difference from the preceding candidate was `Sources/gravity-lang/src/shared/gravity_aot_tasks.h`. Android and Studio tests refer to the earlier player or export noted above. Windows and Linux AddressSanitizer, Linux core and runtime, Windows root and WebAssembly storage checks were repeated with the final header.

## Documentation and remaining checks

The updated offline catalog verified 79 articles. The guide checker verified 95 classifications, 88 topics and 32 Studio identifiers. DocC rendered the current article and all six inbound links from the Windows symbol graphs under Linux with no diagnostics. The Windows converter previously encountered invalid output filenames. See `docc-article.json` and `diagnostics-doc-linux.json`.

The Windows contribution runner marks `python-tests-12` and `python-tests-20` as requiring macOS and Linux respectively. The separate Linux release-install check passed under WSL. This does not turn the Windows runner into the required host. Apple checks remain unavailable. Task completion and publication are pending outstanding platform evidence and independent review. The paired performance report is complete regardless of the result of those gates.

The strict SwiftLint gate promotes warnings to errors across all selected files, including existing engine, editor and Gravity code. It is still open. The separate production-only invocation above used the normal severity levels. Formatting was corrected in the new test files and each passed strict lint. No lint rules, exclusions or existing assertions were relaxed.

The first quick check flagged the three SHA-256 digests in the derived JSON as high-entropy strings. All three matched the two sealed manifests and the raw ZIP. Their canonical values are in [Local raw data](comparison.md#local-raw-data). The derived JSON points there instead of duplicating them. All per-process measurements and comparison values are unchanged.
