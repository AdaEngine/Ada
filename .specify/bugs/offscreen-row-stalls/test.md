# Verification of offscreen row stalls

- **Slug**: offscreen-row-stalls
- **Tested**: 2026-12-26
- **Assessment**: [Offscreen row stalls](assessment.md)
- **Fix**: [Changes](fix.md)
- **Result**: verified

## Summary

The filtered list now recovers its visible rows without creating the entire remainder. An empty track can no longer select and move a key from a different channel. The real pointer tests also cover the filtered ruler and scrolled row boundaries.

## Checks Performed

These Windows Swift 6.3.1 Debug runs used separate SwiftPM scratch directories with `--no-parallel`. Both filtered commands returned zero after the fix.

| Check | Command or action | Result | Observation |
| --- | --- | --- | --- |
| Reproduction | Contribution Red run `tdd-1798274441802014600` | Reproduced | Both list height modes created 2,000 rows. The rotation channel could move a translation key from 1 to 1.2667 seconds. |
| Row construction | `swift test --filter 'shrinkingListBoundsRowBuilds\|stackAboveVisibleFooterHasNoMountedRows'` | Pass | Two tests, including both heights and recovery. |
| Timeline selection | `swift test --package-path Editor --filter 'timelineEmptyChannelCannotMoveKeysFromOtherChannels\|timelineRulerScrubIgnoresRowFilters\|timelineScrolledMarqueeUsesVisibleRowCenters'` | Pass | Three tests on production timeline input. |
| Regression and type checking | Build and test AdaUI, EnvironmentValues, Studio hierarchy, workspace, animation and scene groups | Pass | 793 engine tests and 254 editor tests. The full filters are recorded in `axis-full.log` in the worktree build directory. |

## Output Excerpts

Green run `tdd-1798275301649315100` passed both filters. The expanded run reported the following results.

```text
Test "Shrinking a scrolled list never mounts the whole filtered result" with 2 test cases passed
Test run with 793 tests in 122 suites passed
Test timelineEmptyChannelCannotMoveKeysFromOtherChannels() passed
Test timelineRulerScrubIgnoresRowFilters() passed
Test timelineScrolledMarqueeUsesVisibleRowCenters() passed
Test run with 254 tests in 23 suites passed
```

## Residual Risks

These tests exercise construction, layout and input. Display timing, rendering validation and cross-platform coverage are tracked in the [Studio performance report](../../../specs/073-adaui-studio-performance/results.md).

## Recommendation

Keep the row-count and selection checks in both test targets. They reproduce the original failure independently of machine speed.
