# Verify subscription identity and rebuilt environments

- **Slug**: environment-subscription-copies
- **Tested**: 2026-12-26
- **Assessment**: [Diagnosis](assessment.md)
- **Fix**: [Changes](fix.md)
- **Result**: verified in focused tests

## Reproduction

Run `swift test --no-parallel --filter 'EnvironmentValuesTests|EnvironmentPropagationTests'`. The mounted view fixture subscribes to an action. A new action updates the displayed value. In the original code changing an unrelated label increased its body count from three to four. The test now requires the count to stay unchanged and verifies that replacing the action afterwards displays the new result.

## Evidence

The Windows contribution checks rebuilt AdaUtils and the selected Swift Testing suites from the worktree using Swift 6.3.1. The four failures in the 25 unit cases included repeated merging (version 3 instead of 2) and the incorrect change notifications after copying an opaque assignment.

| Step | Run | Result |
| --- | --- | --- |
| Red | `tdd-1798311732425166000` | Four failing expectations, including a false subscription change for a copied closure |
| Green | `tdd-1798312694363843200` | All 25 cases passed |
| Refactor | `tdd-1798312762874715800` | All 25 cases passed after formatting |

The isolated integration run passed all 46 cases including the mounted action, collisions, key order, references, missing keys, numeric equality through an existential, newest assigned type, two merges into different parents and the opt-in benchmark. The benchmark uses a real tree of 96 file rows. See [measurements](../../../specs/073-adaui-studio-performance/results.md) for build settings, sample counts and results.