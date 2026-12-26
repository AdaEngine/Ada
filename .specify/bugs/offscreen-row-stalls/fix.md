# Fix for offscreen row stalls

- **Slug**: offscreen-row-stalls
- **Fixed**: 2026-12-26
- **Assessment**: [Offscreen row stalls](assessment.md)
- **Status**: applied

## Summary

A list whose rows are all outside the scroll viewport mounts no rows until the viewport intersects the list again. Timeline drawing and input share visible row geometry. Only a summary row can represent keys from other channels.

## Changes

| File | Change | Notes |
| --- | --- | --- |
| `Sources/AdaUI/DSL/LazyVStack.swift` | Modified | Handle offsets beyond the last row in the binary search and measured-height paths. Allow a following viewport update to mount the clamped range. |
| `Tests/AdaUITests/LazyVStackTests.swift` | Added tests | Count actual row builds after filtering and while viewing a following footer. |
| `Editor/Sources/AdaEditor/Animation/EditorAnimationTimelineModel.swift` | Modified | Use the resolved row count to clamp the offset. Distinguish an empty channel from a summary. |
| `Editor/Sources/AdaEditor/UI/Editor/EditorAnimationTimeline.swift` | Modified | Use the current row geometry and visible time span when drawing labels and keys. |
| `Editor/Sources/AdaEditor/UI/Editor/EditorAnimationTimelineInput.swift` | Modified | Limit selection to the inclusive row centers inside the marquee. Keep ruler input independent of the row list. |
| `Editor/Tests/AdaEditorTests/EditorAnimationTimelineInteractionTests.swift` | Added tests | Exercise real pointer input and key selection with empty, filtered and scrolled rows. |

## Tests added

- `shrinkingListBoundsRowBuilds` checks the count and recovery after reducing 10,000 rows to 2,000 with explicit and measured heights.
- `stackAboveVisibleFooterHasNoMountedRows` checks both height paths with the whole list above the viewport.
- `timelineEmptyChannelCannotMoveKeysFromOtherChannels` checks that an empty channel cannot move another track's key.
- `timelineRulerScrubIgnoresRowFilters` checks the sampled time under filtering.
- `timelineScrolledMarqueeUsesVisibleRowCenters` checks inclusion at the boundary of the scrolled selection.

## Local verification

The Windows contribution runner executed Swift Testing with the first two method names as a combined root filter and the last three as an Editor filter. The command used separate SwiftPM scratch directories, `--no-parallel` and the real list and timeline implementations. The Red run `tdd-1798274441802014600` reproduced the full-list build and the unintended key movement. Green run `tdd-1798275301649315100` passed both filters. See the [verification report](test.md) for the final repeat and related checks.

## Deviations from assessment

None for this defect. The [broader performance work](../../../specs/073-adaui-studio-performance/spec.md) also reuses unchanged rows and timeline projections. Existing scroll targets, overscan and undo rules still apply.