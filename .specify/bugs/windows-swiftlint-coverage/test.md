# Compiler-log and publication tests

- **Result**: verified

A real Windows compile reproduced the zero-file summary on SwiftLint 0.65.1. The native availability probe detects this case. The publication regression failed before the change and passed after it, including error, unknown output, normal coverage and unmapped cases. The failing workflow test from the Windows run reproduced locally and the updated test passed. Hosted analysis and the simulator are still required.
