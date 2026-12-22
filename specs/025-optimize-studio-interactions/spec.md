# Ada Studio responsiveness in large documents

**Branch** `main` · **Created** 2026-12-13 · **Status** Draft for review

**Request** Address the performance findings from the Studio audit, starting with graphs. Compare measured results before and after each area of work.

## User Scenarios & Testing

### 1. Navigate and edit a large graph (P1, first delivery)

An author can pan, zoom and drag a card without waiting for thousands of distant cards. In the Windows audit, panning with six visible cards fell from 76.4 displayed FPS at eight nodes to 11.5 at 1,008 and 4.3 at 3,008. These observations came from a different build and serve only as reproduction guidance.

- Given the same six visible cards, adding hidden nodes on either axis must leave the visible cards, ordering and wires unchanged. Moving the viewport must reveal newly visible content immediately.
- Given a wire crossing the viewport with both ends outside, the visible portion must remain drawn and selectable. Include curves that turn back, near-edge sockets, selected strokes, groups, notes and incomplete documents.
- Given a selection in Shader Graph or Animation Graph, drag, cancel, reconnect, marquee, Fit, undo, redo, save and reopen must retain their current semantics. Moving cards must keep wires attached throughout the gesture. Rig controls retain their existing interaction.

### 2. Select objects and manipulate scenes (P1)

A level author can alternate between two entities on a fully loaded 5,000-cube scene without the roughly one-second pauses observed in JSON scenes. Test ordinary YAML and JSON independently. Check the inspector, hierarchy, live transform, undo, file conflict handling and saved state after reopening.

For scenes with mesh placements or CSG, moving an unrelated object should leave the other groups intact. For 2D previews, verify empty scenes and nested UI after parent changes, enablement, camera changes and removal of the last UI object.

### 3. Edit long source files (P1)

A programmer can insert and delete text near the beginning, middle and end of a 50,000-line file without repeatedly processing all unchanged lines on the input thread. Compare against 1,000 lines. Verify exact text, selection, caret, search, folding, syntax spans, undo, redo and reopen after single and multiline edits.

### Edge cases

Handle duplicate or missing references in drafts, empty graphs, rapid camera changes, stale document revisions, split panes and document closure. Test paste, mixed Unicode including combined characters, CRLF, empty final lines, automatic wrapping and edits crossing folds.

## Requirements

- **FR-001** Camera-only changes must reuse unchanged graph data. Visible work should follow the visible region and intersecting curves. Edits invalidate affected bounds, ports, groups and connections. Preserve existing paint order, input ownership and diagnostic feedback.
- **FR-002** Avoid repeated all-node membership scans for group bounds. Keep animation canvas history within the existing 100-entry limit across gestures and ordinary edits. A cancelled gesture creates no entry.
- **FR-003** Selection and disclosure updates must avoid a full scene encode and decode on each change. Expose up-to-date state to saves, exports, tools and document readers. Preserve existing JSON and YAML compatibility, dirty state and undo semantics.
- **FR-004** Avoid rebuilding unrelated markers, placements and CSG sources during transform drags. Reuse 2D preview lookups and transforms until their dependencies change. Check these audit risks against actual workloads before changing the affected paths.
- **FR-005** Ordinary text edits must reuse unchanged line information. Maintain the existing 128-entry undo limit and bound the extra storage for a run of small edits. Preserve external document replacement and Unicode correctness.
- **FR-006** Preserve visual output and user controls. No file migration, new UI, quality reduction, lower input sampling or frame cap. Release inactive caches with their owning documents.

## Success Criteria

- **SC-001** Compare matched Windows Release runs on the same machine and local main snapshot. For the 1,008 and 3,008 node fixtures, target at least twice the baseline displayed FPS and at least a 50% reduction in p95 displayed interval during panning. Target 60 FPS where the small graph sustains it. Report any missed target. Verify grouped zoom response and the 8-node control separately.
- **SC-002** For four alternating selection clicks in a fully loaded 5,000-object scene, target at least 75% lower worst displayed interval and no pause over 250 ms. Check idle and hierarchy scroll independently.
- **SC-003** Target at least 50% lower p95 input-to-visible-edit time on the 50,000-line sample. Validate delivered edits and report input latency independently from presentation intervals. Check small-file and idle controls for regressions.
- **SC-004** Report median and spread over at least three valid runs per core condition, with raw captures, duration, frame counts, display FPS, p95, p99 and maximum intervals. Use separate CPU traces and memory checks. Verify visible results and input on the real editor, including affected shared platforms when available. Identify unavailable checks explicitly.

## Assumptions

The 13 December audit supplies fixtures and the starting scenarios. The local main checkout contains unrelated work that stays unchanged in both builds. A change to the tested source snapshot requires a new baseline. Use a foreground 3840 × 2088 physical client at 150% on the same display, fixed input, warmed assets and no concurrent compilation. Exclude lost focus, loading and interrupted gestures. Text views can skip presentations between edits.

## AdaEngine Design

AdaEditor owns shared node canvas geometry, editor-specific graph state, scene documents, preview and hierarchy synchronization. AdaUI owns text indexing and edit history. Follow the existing animation authoring design, Shader Graph guide and scene editing contracts. Keep caches local to each owning model or view and keyed by the data that affects them. A single global cache risks cross-document reuse. Wire culling alone leaves full document traversal. Preserve a correct full refresh for structural replacements and unknown revisions.

This work changes internal performance and retains existing presentation. Use the existing rendered audit captures as visual references and compare matching states. It introduces no new visual direction. The native Windows editor is the measurement target. Shared code must stay portable, including macOS and touch input. The separate web shell and game renderer are outside the change.

Update `Editor/Documentation/WindowsPerformance.md` through the existing `Editor/README.md` link. Include a reproducible large graph example, warm scene selection, text input and limitations. Verify navigation, example files and documented commands. Run the relevant Ada contribution checks and independent review before completion.
