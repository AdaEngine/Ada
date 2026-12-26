# AdaUI and Studio responsiveness

**Branch** `codex/adaui-studio-performance` · **Baseline** `ebb6bc12b` · **Created** 2026-12-26 · **Status** Draft for review

Artists want Studio to follow the pointer as smoothly as a high-refresh GPUI editor. The reported panel rate is about 40 FPS. Measure this on the same machine before and after the change. The goals are 120 or more visible updates per second during panel drags on capable displays, shorter waits to edit large scenes and uninterrupted work with animated models.

## User Scenarios & Testing

### 1. Drag panels while editing (P1)

With a project tree, a document and the inspector visible, move the left and right dividers and resize the bottom dock. Repeat with a scene and with the Animator open. Test movement in both directions, release outside the handle, collapse and reopen. The divider follows the pointer, text reflows and the viewport stays aligned. Selection, scroll position, focus and unsaved content survive.

### 2. Scrub, pose and edit a dense clip (P1)

Open a skinned model. Expand tracks, select a bone subtree, box-select and move keys, cancel, undo and redo. Scrub and play, then change clips. A filtered or scrolled timeline must select and draw the expected keys. The playhead, sampled bone pose, inspector and viewport must agree. Changing one key must not reimport the model or lose the camera.

### 3. Open and edit a large scene (P1)

Open a file from the project tree, wait for the first useful image and then edit it. Repeat with a previously opened file. Select, drag and release a transform, undo, redo, save and reopen. Check both a wide hierarchy and a scene with repeated skinned models. Progress, edit readiness and error reporting must stay accurate. Closing or switching tabs during a load must discard stale work.

### Edge cases

Cover an empty scene, malformed assets, a missing resource, hidden panels, a narrow window, display scaling, text wrapping, model replacement and a large offscreen key selection. Keep the existing behavior for external changes, read-only imported clips, cancellation, overlapping edits and undo history.

## Requirements

- **FR-1** Limit layout and drawing work to affected content. Retain unaffected panel state. Preserve final geometry and all input semantics, including pointer capture, modifiers, release and cancellation. Never suppress a necessary update.
- **FR-2** Bound repeated timeline work by the visible rows and time range plus the actual selection. Reuse unchanged hierarchy, pose and model preparation only while their inputs remain valid. Keep preview state separate from committed data.
- **FR-3** Avoid redundant scene reads, decoding, imports and full-document processing. Keep the UI responsive through preparation and commit. Preserve progressive display, edit guards, entity identity, format compatibility and unmodified data.
- **FR-4** Keep work and retained memory bounded to their owners. Release resources on close or replacement. Preserve actor isolation, permissions, per-document revisions and stale-result checks.
- **FR-5** Preserve current appearance, controls, shortcuts, accessibility, localization, rendering quality, playback speed and project formats. Do not trade responsiveness for dropped edits, lower resolution, hidden panels or reduced scene detail.

## Success Criteria

| Workload | Acceptance and evidence |
| --- | --- |
| Panel movement | In a foreground Release Studio window on a 120+ Hz display, target at least 120 distinct divider positions/s during sustained motion and p95 CPU frame work at or below 8.33 ms. Report actual presentation intervals, p99, longest pause and endpoint error. Verify final placement to within one physical pixel after rounding. Measure an ordinary document and report populated scene and Animator costs separately. |
| Layout | On repeated clean layouts, unchanged subtrees perform no extra layout passes. During width changes, measure rebuild, measurement and placement counts and p95 cost. Verify the same frames, hit targets and wrapping as a fresh layout. |
| Animator and models | Exercise 80,000 keys and a many-bone fixture with most rows offscreen. Aim for p95 below 8.33 ms per warm input update and no pauses over 50 ms during normal scrubbing and selection. Check end poses, changed keys, undo and original model bytes. |
| Scene loading and edits | Report cold and warm file-open time to first useful image and edit readiness separately, including longest UI stall. Target a 30% reduction in the slow stages on a large example. Measure selection, drag and release separately on 1,000 and 10,000 entities. Target p95 below 8.33 ms during continuous edits and no main-thread pause over 50 ms during preparation. |
| Regression control | Compare at least three matched runs with the same build mode, fixture, camera, scale and quality. Record the machine, screen, sample counts and cache state. Verify cancellation, error paths, re-opening and memory after repeated cycles. Disclose missed targets and unavailable platform checks. |

## Assumptions

Windows desktop is the first measurement host. Check shared behavior on macOS and Linux and exercise affected shared code on other supported hosts where available. Hardware, compositor limits and GPU-heavy scenes can cap presentation. Report actual displayed motion separately from CPU throughput, input counts and simulation ticks. GPUI is a responsiveness reference. A parity claim requires an equivalent measured workload in both editors.

## AdaEngine Design

AdaUI owns layout, invalidation and retained nodes. Studio owns workspace sizing, timeline interaction, model preview, scene preparation and edit history. Shared animation and scene code may change only where measurements demonstrate redundant work. Respect the [animation authoring contract](../../Documentation/Designs/animation-authoring.md), [scene loading behavior](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md) and [viewport presentation rules](../../Editor/Documentation/ViewportPerformance.md).

Prefer local invalidation, bounded reuse and incremental work over an engine rewrite, a global cache or a frame-rate override. This revision proposes no new controls, visual design, scheduling policy for idle windows, renderer replacement or dependency on GPUI. Bugs with an existing behavioral contract retain their own reproduction and regression checks.

Update [Large scene loading](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md) and [Animation authoring](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAnimationAuthoring.md) for Studio users, linked from [AdaEngine Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Verify opening a large scene, moving a divider, editing a bone and saving a reversible edit. Explain how to distinguish a loading wait, a slow interaction and a display limit. Check DocC links, offline guides and the documented example.
