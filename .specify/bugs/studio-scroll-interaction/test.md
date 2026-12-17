# Bug Verification: Studio scrolling and draggable thumbs

- **Slug**: studio-scroll-interaction
- **Tested**: 2026-12-17
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The staged Windows x86_64 Release reached both ends of Config.ada and Collection.ada in a disposable copy of the reported project. Wheel input over a reference annotation scrolled the source, and a reference annotation still opened its menu when clicked. The overflowing Project Navigator reached the last row.

## Checks Performed

| Check | Command / action | Result | Notes |
| --- | --- | --- | --- |
| Native reproduction | Open the copied sources in the Windows Release and scroll with the mouse | Pass | Config.ada reached line 78 and Collection.ada reached line 317. Both files returned to line 1 by dragging their vertical thumbs and reached the last line by dragging down. |
| Horizontal thumb | Drag the bottom thumb in Collection.ada | Pass | The text moved horizontally with the same visible source lines. |
| Project Navigator | Expand Assets, Components and UI, scroll to the final file and drag the thumb to the top | Pass | The last row, Config.ada, appeared with the wheel. The thumb restored the first rows. |
| Focused regression | Swift Testing filter ScrollInteractionTests | Pass | 11 tests passed in both Green and Refactor. Red recorded the expected failures for annotated reconciliation, wheel routing and reversal, lazy rows, captured input and thumb travel. |
| AdaUI regression suite | Swift Testing filter AdaUITests on Windows | Pass | 747 tests in 113 suites. |
| Full engine regression suite | Windows Swift Testing, no parallel suites | Pass | 3,709 tests in 658 suites. |
| Lint | Strict SwiftLint on the eight edited Swift files | Pass | No violations. |
| Distribution | Windows Release build and standalone packager smoke | Pass | Staged version scroll-fix-8b60e1a33. |

## Output Excerpts

The Windows engine run reported 3,709 passing tests. Native evidence is saved in the local QA directory as config-bottom.png, collection-bottom.png and navigator-bottom.png.

## Residual Risks

Native macOS and Linux interactions were unavailable on this Windows host. Precise-wheel phase routing ran in the mounted event tests.

## Recommendation

The staged Windows Release contains the verified fix for the reported Windows workflows.
