# Verification of Linux workspace refresh

- **Slug**: linux-import-refresh
- **Tested**: 2026-12-26
- **Assessment**: [Diagnosis](assessment.md)
- **Fix**: [Changes](fix.md)
- **Result**: verified

## Reproduction

Run `swift test --package-path Editor --no-parallel --filter 'EditorImportRefreshTests|EditorVoxelModelTests'` on Linux. For the original implementation use an external timeout. A blocked reader can outlive cancellation of the calling test task. The first regression compares the pipe targets of a short-lived child with the descriptor links remaining in the parent. It does not depend on unrelated activity in a parallel runner.

## Evidence

On Ubuntu 24.04 x64 with Swift 6.3.2, a local SwiftPM package compiled the command types, host environment code and exact Linux runner from the editor with the checked-in Swift Testing suite. The parent test waited up to 16 seconds after compilation and required the child suite to start and finish.

| Phase | Local contribution run | Outcome |
| --- | --- | --- |
| Red | `tdd-1798308976944853300` | The process started the pipe test, then timed out waiting for the output drain. The earlier unbuffered diagnostic showed the child had exited. |
| Green | `tdd-1798309011314961500` | All three cases passed in 64 ms. |
| Refactor | `tdd-1798309082061157300` | All three cases passed again. |

On the same host an additional stress test ran the Git root query in a disposable non-repository directory. It cancelled every third caller and checked exit code 128 and nonempty diagnostics. One baseline run stalled before its sixtieth call. Another completed 500 calls with 1,029 descriptors open. The updated runner completed 1,800 calls in 5.25 s. Open descriptors measured 32 after 20 calls and 35 after 1,800.

## Cancellation after the first output

The existing `processRunnerCanCancelRunningProcess` also failed on both the unmodified checkout and the pipe change. A worker launched `/bin/sleep` with SIGTERM blocked. In three attempts the child exited normally after 750 ms even though the runner requested cancellation after 100 ms. Its Linux `SigBlk` value was `fffffffe3bfbea27`. Clearing only the SIGTERM bit for launch gave `fffffffe3bfbaa27`. All seven attempts then ended with signal 15 after 103–109 ms.

The additional regression starts cancellation after the child has emitted its first bytes. The local Red run `tdd-1798310790018257600` received "ready" then exit code zero after a second. Green `tdd-1798310810902950500` ran all four checks in 48 ms and Refactor `tdd-1798310838835165600` in 55 ms. In the full Linux editor build the repeated voxel import and drop took 0.23 s in the first successful combined run following the pipe fix.
