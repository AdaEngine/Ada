# Implementation plan

## Starter and playback

Keep the existing project-relative mannequin path. Package an offline derivative of the compatible CC0 source with only the in-place idle, walk, forward jog and airborne clips. Retain the existing mesh, skeleton and inverse binds. Record the source and output digests and the retained clip names in the project notice.

The starter authors the model's idle pose and playback controls on its visual child. Expose AdaScene's existing playback component through the fixed browser Player and the native-exported authoring contract. Force authored animation controls to remain paused while editing. The starter AdaScript selects clips using the existing reflected playback fields. It owns position, jump, respawn and camera, and syncs clip switches to actual player state. Use Shift as a named input action. New 3D starter snapshots carry these changes through both Create entry points. Existing snapshots retain their own source, model and input bindings.

## Measurements and documentation

Record an initial failing creation and ZIP test. Exercise the resulting mode and movement through the real browser Player, not a stand-in. Check idle, walk, run, release, jump, lost focus, camera orbit, spawn reset and save/reopen/ZIP. Use the existing browser probes to compare submitted frame times with the baseline on the same host, and apply a performance change only when the measurement establishes its benefit.

Update the starter instructions in `Editor/Documentation/StudioWeb.md`, the link context in `Editor/Documentation/EditorGuide.md`, and the corresponding offline guide catalog. Verify both language catalogs, the native editor export contract, the Windows and WASM builds, and the scoped browser and full contribution checks. Obtain independent review.
