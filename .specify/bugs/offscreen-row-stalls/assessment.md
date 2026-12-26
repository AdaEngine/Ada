# Offscreen row stalls in long Studio lists and animation timelines

- **Slug**: offscreen-row-stalls
- **Created**: 2026-12-26
- **Source**: Studio performance report in the project conversation
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

Studio stalls while working with a dense animation or a large scene. Resizing and editing panels can be slow. This assessment isolates violations of the existing visible-row contract. It does not attribute all dropped frames to these paths.

## Symptom

A filtered hierarchy can instantiate every remaining row before scrolling to its new end. Selecting a narrow region of a dense timeline can rebuild the entire rig once per row. An empty expanded channel can also draw, select and start a drag on keys from unrelated channels.

## Reproduction

1. In a real AdaUI scroll view, scroll a 10,000-row list near the end. Shrink the data to 2,000 entries. Track every row built from the update through layout and check the clamped last visible row. Repeat with known and measured heights. Scroll past a whole stack to a footer and back.
2. Open the existing timeline fixture, expand the channels for Bone A and query the empty rotation row at its translation key. Click or box-select it. Check the selection, cancel and confirm the underlying clip remains intact.
3. Drive the real timeline input on a dense rig with most rows scrolled away. Drag a small selection in both directions. Check the exact selected keys, including row centers at the boundary, and record event time. Change the filter and verify the clamped offset. Scrub the ruler and verify the preview position.

## Suspected code paths and root cause

- `Sources/AdaUI/DSL/LazyVStack.swift` promises near-viewport construction. Both paths in `visibleRange()` fall back to the full range below the last row. Reconciliation calls it before `ScrollViewNode.performLayout` can clamp its old offset.
- Section 11.5 of [Animation authoring](../../../Documentation/Designs/animation-authoring.md) requires bounded queries. `EditorAnimationTimelineModel.verticalOffset` derives a whole new row array. The marquee loop reads it for every row and the drawing loop for each visible row. Mouse movement builds rows even for ruler seeks. A missing channel track falls back to a node-wide scan.

Confidence is high for the excess work and channel mix-up. The contribution to end-to-end frame time requires separate measurements.

## Proposed remediation

Return an empty range for a fully out-of-view stack. Preserve the established height, overlap, overscan and target rules. Verify clamping repopulates visible rows. Resolve timeline geometry once per operation, restrict queries to intersecting row centers and visible times, and distinguish summary rows from empty channels. Preserve key identity, additive selection, clipping, cancellation, stale drag protection and editing through the shared authoring service.

## Files and tests

- `Sources/AdaUI/DSL/LazyVStack.swift`
- `Tests/AdaUITests/LazyVStackTests.swift`
- `Editor/Sources/AdaEditor/Animation/EditorAnimationTimelineModel.swift`
- `Editor/Sources/AdaEditor/UI/Editor/EditorAnimationTimeline.swift`
- `Editor/Sources/AdaEditor/UI/Editor/EditorAnimationTimelineInput.swift`
- `Editor/Tests/AdaEditorTests/EditorAnimationTimelineInteractionTests.swift`

Test real row construction and recovery, scrolled and filtered selection, empty channels and dense input. Run the existing AdaUI list, editor hierarchy and animation suites.

## Risks

Guard against a blank list after clamping, invalid measurement reuse, incorrect row edges and stale selections. Keep the existing visual layout, accessibility, public API and saved data formats.

## Open questions

No change to the accepted behavior is required. Native display timing and the other causes of scene loading latency are separate evidence.
