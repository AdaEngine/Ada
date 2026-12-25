# Verify the Linux Studio worker build

- **Result**: verified
- **Fix**: [Guard the Studio project-command dispatcher on Linux](fix.md)

The original GitHub job stopped during AdaEditor compilation. The same signed worker test filter built and ran under Ubuntu WSL with Swift 6.3.2 and the Go worker fixture. Swift Testing reported 12 tests in two suites, including signed worker process cancellation. The optional packaged-panel check skipped as configured.

Verified the contributor workflow routes the shared dispatcher to the existing desktop project-command tests. The Linux native extension job remains in CI. The patch also received independent source review.
