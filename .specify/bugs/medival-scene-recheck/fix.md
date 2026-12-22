# Window Play frame time in the Valley siege

Metal System Trace revealed gaps between submissions and expensive fragment work.
The CPU samples showed repeated scene checks, material setup, index validation
and view reconciliation. The original stall probe measured roughly 3.5 ms
per tick checking imported models even when none of the references changed.

- Model3DSourceSystem uses a world-local change cursor. Reconcile all sources on
  first use, source/state edits, membership changes and lost history. Capture
  the cursor before awaiting imports so edits during loading remain visible.
- Native graph material cache hits reuse the WESL root and avoid constructing
  an archive URL. Use the same Metal gather permutation as the built-in
  surface for the same PCF footprint. WebGPU archive lookup stays unchanged.
- The companion SAGA change packs indirect arguments for a group of indexed
  draws into one buffer. Each draw retains its own validation and offset.
  Permit the next list to enter the ordered Metal queue after the drawable
  copy commits. Surface retirement and GPU completion still protect the copy.
- macOS Window Play opts into at most two pending presentations. Ordinary
  Metal windows retain single-presentation backpressure. In-viewport Play
  uses the editor's existing window.
- Direct script strings in built-in Text now notify the label separately.
  A temporarily invalid input retains the last valid text while the scene
  reports a diagnostic. Custom factories still use normal argument validation.
  Entity menu updates have a separate observation scope in the Play toolbar.

Build with ADAENGINE_SAGA_PACKAGE_PATH set to the matching sibling SAGA checkout.
The changes keep native resolution, scene assets, shadow taps and effects.
No project content or graphics quality settings are changed by the fix.
