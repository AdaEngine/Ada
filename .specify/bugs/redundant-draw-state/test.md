# Draw submission verification

- **Result**: verified

The four-emitter GPU test reported four draws before the fix. It now produces one draw, preserves each color and updates a non-leading material. A separate meshlet test exposed a case where combining materials changed the cluster map with culling disabled. Excluding those parts restored the map. The indexed draw test changes geometry and a material and uses nonmonotone first-instance offsets.

In paired Windows Vulkan release runs at 1440 × 810, the main pass in Many Lights went from 450 indexed commands to 10 with 8,442 indexed instances and 415,014 submitted indices in both versions. Pica Pica retained all 190 indexed commands and 489,039 indices. Deferred command construction dropped from 2.240 to 0.058 ms and from 0.989 to 0.297 ms respectively. The timing runs used the matching SAGA implementation, including its Windows presentation queue changes.

The isolated Windows rendering run passed 511 tests and skipped 32. The focused run passed 40 and skipped two. The companion SAGA checks passed 239 tests. An earlier run under build load failed two timing-sensitive lighting checks. Fast-turn variation was also observed on the baseline. No tolerances changed.

These results verify the reproduction on Windows. The contribution check remains blocked on the platform matrix.
