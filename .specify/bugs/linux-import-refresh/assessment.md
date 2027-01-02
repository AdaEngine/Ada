# Model import can stall on a Linux source control refresh

- **Slug**: linux-import-refresh
- **Created**: 2026-12-26
- **Source**: EditorVoxelModelTests on Ubuntu 24.04 x64 with Swift 6.3.2 during performance work 073
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Reproduction and impact

Run the Studio test `EditorVoxelModelTests.importsVoxFiles` repeatedly on Linux. Importing the same model twice and dropping it into Assets are both supported. In the combined editor run `studio-h3.log`, the import test stopped making progress for over four minutes. The test process had no child process left and was waiting when the six-minute suite timeout expired. This is intermittent. Other runs on the same host have passed.

The test waits for the workspace source control refresh after each import. A new standalone project without a repository asks Git for its root. A separate local reproduction compiles the original `EditorProcessRunner`, `EditorProcessCommand` and `EditorHostTools` and invokes that same short-lived read in an isolated empty directory. One run stalled between calls 40 and 60. A traced run completed 500 calls in 2.18 s but file descriptors increased from 69 at call 20 to 1,029 at call 500. The increase of two per call continued after every child reported termination.

## Suspected code path

`EditorViewModel.refreshSourceControl` waits for the repository service. The Linux runner in `Editor/Sources/AdaEditor/Tooling/SwiftTooling.swift` must join both pipe readers and reap the child before returning. It relies on Foundation file handle readability callbacks for both data and end of file. Output reads can outlive a fast process. The observed open descriptors include read ends of pipes. A regression test should identify the exact pipe inodes of a completed command so unrelated descriptors cannot affect the result.

## Expected remediation and checks

Keep the existing source control provider, commands, cancellation, process group supervision, streaming output and bounded diagnostics. Make completion and lifetime of both Linux pipe readers explicit. Test short commands with empty and non-empty output, repeated imports, fast cancellation, bounded capture and process termination. The scope is Linux process output during workspace refresh. Windows has a separate runner.
