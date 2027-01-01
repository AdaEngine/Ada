# Instance upload verification

- **Result**: verified

The marked-prefix test initially failed nine checks on the previous implementation. Adding a skipped write exposed three more failures. All twelve checks now pass after changing the middle instance, skipping an upload, shrinking the active range and growing it again in every frame slot. A pending tail that already matches the CPU snapshot reaches the buffer when it becomes visible.

The Vulkan test holds back the queue, writes a 128 KiB buffer twice and checks the GPU copy of the first write. It also checks large and small partial writes, first mapping, stable pointer identity and an upload through the mapped pointer.

The focused Windows run passed 50 tests and skipped three. In two runs of each version on 40,000 rotating cubes, average preparation time per update fell from 4.894 to 2.192 ms. The upload portion fell from 2.243 to 0.336 ms. Both versions issued a single indexed geometry draw for 480,000 triangles. Captures at rest and after four rotation steps matched the original PNGs byte for byte.

The full Windows rendering run passed 513 tests and skipped 32. The 120-frame SolariComparison smoke run encoded all frames at 1440 × 810. Across six paired uninstrumented runs with 40,000 rotating cubes, median FPS rose from 115.5 on the original engine pair to 166.1 after both changes. The median of per-run p95 frame times fell from 10.84 to 7.91 ms.

This verifies the reproduction on Windows with Vulkan. The cross-platform contribution check remains blocked on the platform matrix.
