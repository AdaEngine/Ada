# Script property and HUD geometry regression checks

- **Result**: verified

The focused Windows test first failed because the observed scene rebuilt during geometry updates. Extending the catalog with a native view reproduced the same problem in the initial standard-catalog-only fix. The final regression exercises a mounted bar, changes its width from 40 to 80, checks the offset and then moves the bar another 15 points without changing its width. The scene stays mounted and its revision advances. A second test alternates field reads and writes across two live VMs, checking the final values and diagnostics.

The recorded red, green and refactor runs cover these cases. The Swift 6.3.1 debug executable ran AdaUITests and AdaScriptingTests in serial mode. Of 1,126 tests in 195 suites, 1,118 passed and eight opt-in or platform cases were skipped. Earlier partial relinks with stale descriptor clients crashed. Recompiling the consumers including NativeViewSessionTests resolved the mismatch.

On the 120-enemy Windows Release workload an exploratory full-frame trace went from 60.35 to 45.71 ms. The UI scene invalidation span fell from 8.94 to 0.03 ms. Before the fix 8.40 ms overlapped the physics step, so these spans must not be added. In a separate instrumented run the median native step took 0.001 ms. The raw traces are local to the game workspace.

## Scope

This verifies the local reproduction. Windows game timings are wall-clock measurements including scheduling latency. Full contribution checks and cross-platform validation require the corresponding runners.
