# Verification of WGSL compiler stack fix

- **Date** 2026-12-11
- **Result**: verified

The unchanged Metal Dynamic GI test `offPath` exited with SIGBUS before the fix and passed after rebuilding. Its crash report placed `WGSLParser.prefix()` in the guard page of a Swift cooperative worker stack. A separate probe measured a 524 KiB caller stack and an approximately 8 MiB compiler worker stack, and confirmed propagation of the original compiler error.

| Check | Result | Evidence |
| --- | --- | --- |
| Original Dynamic GI reproduction | Passed after fix | Same scene and assertions, with process exit 138 before the fix and 0 after. |
| Focused Metal GPU suite | Passed | Five tests passed across Dynamic GI, screen probes, surface cache, and hardware path tracing. |
| Full macOS GPU filter | No process crashes | Of 501 selected tests, 478 passed after retries, 22 were skipped, and one failed an assertion. All 63 tests that previously terminated with SIGBUS completed normally. |
| WESL/compiler SwiftPM suites | Passed | 24 tests passed across six suites. |
| SwiftLint comparison | Existing findings | The 17 findings also occur on `HEAD` in the same two files. No new findings. |

The repeatable remaining test failure is `DynamicGlobalIllumination/gpuTime`. It expects a `globalIllumination` timing sample, while SAGA command-buffer timing currently measures only the SPIR-V path. The screen-probe lighting assertion passed on a quiet rerun. The baked-lighting test passed once its isolated screenshot directory existed.

The editor's separate Swift metadata stack failures are outside the GPU parser fix. The complete GPU rerun uses the original GPU test filter and isolates renderers and golden-frame output directories per process.
