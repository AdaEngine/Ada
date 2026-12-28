# Bug verification — AdaScript query slots

- **Slug**: adascript-query-slots
- **Tested**: 2026-12-28
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The unchanged two-coordinate system met the requested 5 ms target on 10,000 active entities
in both the VM and a compiled native export. It also met the target with component schemas
authored in AdaScript. The test verifies component values and confirms that the scheduler
never calls the optional Swift replacement. Results are hardware- and workload-specific.

## Checks performed

| Check | Action | Result | Notes |
|---|---|---|---|
| Reproduction | Release scheduler, Apple M3 Pro, macOS 26.6.1, Swift 6.3.2, base `351e1f61e` and working sources | Pass | Two matching archetypes, an inactive row and a row without velocity. Verified every position and velocity after the first update, warm-up and final update. |
| New and existing behavior | `swift test --no-parallel --filter 'AdaScriptingTests\|AdaECSTests\|AdaScriptCompilerCoreTests'` | Pass | Swift Testing reported 581 tests in 108 suites with both opt-in performance tests disabled for the debug run. |
| Compiler and export | Regenerate `QuerySlots.generated.c`, compile the VM, exercise host acceptance, decline, missing callback, changed literals and a bytecode round trip | Pass | The generated fixture matches. The VM and native C harnesses also passed AddressSanitizer. |
| Platform checks | Compile and run the same ABI 3 host fixture on macOS and wasm32 in Node | Pass | Verified fallback, fuel accounting and failure without replay at the native entry point. Browser player performance is outside this check. |
| Documentation | `python3 Editor/scripts/update-offline-documentation.py --check` and `python3 scripts/check-docc-guides.py` | Pass | 72 offline guides, 95 guide classifications, 88 topics and 29 Studio IDs. |
| Style and manifest | SwiftLint strict on 15 Swift files, whitespace checks and SwiftPM manifest inspection | Pass | Only the new script fixture exclusion changes the manifest. |

## Benchmark setup on the original revision

The measurements and checks below used the working tree based on `351e1f61e`.
The local Metal fixture adjustment was separate from the benchmark executables.
The branch on top of the newer main retains main's cross-platform GPU fixture.

A standalone compile of the original Metal fixture with SwiftPM's release arguments
reproduced the actor-isolation error. Compiling it with the local main-actor helper
succeeded. The unmodified revision and the change to isolation alone each logged nine
failed texture copies in the debug Metal test. Matching the input image to the BGRA
snapshot removed all nine failures with the same pixel assertions.

## Final benchmark results before rebasing

On the final bridge implementation, the same movement system took 3.14 ms in the VM
and 3.29 ms in AOT. The original implementation took 143.43 and 44.72 ms in the paired
run. The new p95 was 4.35 and 4.07 ms respectively. With script-defined component layouts
the medians were 3.51 and 3.68 ms, with a p95 of 5.03 and 5.41 ms. A separate high-load
run reached 13.02 and 13.89 ms p95 on the movement system. These are measurements of
a single scheduler update on an M3 Pro.

## Earlier results

The budget test uses three fresh processes per backend, five warm-up updates and 21 measured
updates. It failed before implementation at 94.70 ms in the VM and 30.48 ms in the native
export. It passed after binding slots at 2.51 and 2.66 ms. The refactor run passed again at
2.19 and 2.36 ms. The first prototype still exceeded the budget. It copied field descriptors
inside the row loop. The final implementation reuses descriptors and borrows the world
once per traversal of the compiled stores.

Seven interleaved pairs of fresh processes then ran the same source, using five warm-up
updates and 21 measurements in each process. The table shows the median of process medians
and the nearest-rank p95 of all 147 individual measurements per variant. No outliers were
removed. The two conditional cases use five pairs with three warm-up and 13 measured updates.
These measurements preceded the explicit SparseSet type annotations and registry cleanup. The same 581-test
suite passed again after those annotations, and SourceKit verified both accesses with Swift 6.3.2.

| Work on 10,000 active rows | VM before / after, ms | VM p95 after, ms | AOT before / after, ms | AOT p95 after, ms |
|---|---:|---:|---:|---:|
| Position plus velocity | 99.31 / 2.21 | 2.45 | 30.16 / 2.36 | 3.45 |
| Local component views | 81.14 / 2.20 | 2.79 | 21.39 / 2.39 | 3.96 |
| Script-defined schemas | 100.36 / 2.43 | 2.68 | 29.84 / 2.55 | 4.96 |
| Count and sum entity IDs | 38.41 / 3.15 | 4.64 | 4.23 / 4.00 | 4.40 |
| Single numeric guard | 91.15 / 2.08 | 2.21 | 25.03 / 2.21 | 2.46 |
| Explicit else with continue | 90.99 / 57.09 | 71.93 | 26.06 / 23.75 | 36.28 |

The conditional cases change 6,666 rows and leave 3,334 untouched. Both variants use the
same expected values. In separate longer runs of three processes with 401 measured updates
each, the direct movement VM stayed within budget on every update. The native export exceeded
5 ms on 14 of 1,203 updates. Its p95 was 2.97 ms and its maximum was 13.35 ms. The VM p95 was
2.88 ms. At 100,000 rows the same system took 22.16 ms in the VM and 23.31 ms in the native
export. Controls at 100 and 1,000 rows also passed the correctness checks.

## Regression coverage and limits

The tests include assignment order, false predicates and NaN ordering, mixed payloads in
later chunks, row identity after removal, journal and tick updates, fuel exhaustion, host
fallback, member shadowing, replaced classes, bound iterators, nested loops, lease expiry
and reload. An unoptimized loop with arbitrary control flow still incurs dynamic property
access. The measurements cover one system and exclude setup and rendering.

The separate language matrix checked 15 modes across eight kernels, including 12,600 new
batches. A further 1,440 paired batches checked both AdaScript backends against the original
build without ECS. The AOT executable for those kernels was byte-identical. Every VM kernel
had both a faster and a slower round. The measured gain applies to the ECS bridge.

## Reproduction in a checkout

The in-tree test also passed on this host. A Release run reported 2.69 ms median and
4.16 ms p95 in the VM, 2.45 ms median and 2.74 ms p95 in the native export.

Run the following on an otherwise idle macOS host with the bundled Gravity dependency.
The in-tree probe uses a second system with dependent stores. It checks every final row
and reports median and p95 without imposing a machine-dependent time limit on CI.

```sh
ADAENGINE_PERF=1 swift test -c release -Xswiftc -enable-testing --no-parallel --filter NativeQuerySlotTests/tenThousandRows
```
