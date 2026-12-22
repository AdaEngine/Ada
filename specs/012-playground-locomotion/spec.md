# Playground character locomotion and Play frame pacing

- **Created** 2026-12-06
- **Status** Draft for approval
- **Scope** The browser Playground 3D starter and its Play runtime.

## User experience

The starter character idles when the player releases the controls, walks when the player holds WASD or the arrow keys, and runs while the player also holds Shift. The walk and run visibly move the legs and arms in a repeating cycle. The character faces its travel direction, responds immediately to changes in input, and keeps its trailing third-person camera. Releasing Shift while moving returns to a walk. Releasing the movement keys stops locomotion. Jumping uses a short airborne animation or pose and resumes the appropriate grounded animation on landing. Losing game focus clears held movement and sprint keys.

New 3D projects store the controller and animation asset with the scene. The character and its camera remain editable, and the same controls work after saving, reopening, or exporting and importing the project. Restarting Play restores the authored spawn and idle state. Existing projects keep their authored assets and input actions. The project keeps its current shape and layout in the editing viewport.

## Implementation boundaries

- Derive a compact model from the CC0 Quaternius Universal Animation Library using the compatible in-place idle, walk and forward-run clips. Include a suitable jump pose or clip if it fits the budget and correctly matches the controller's single jump. Verify the source and retained clip names and preserve attribution and provenance alongside the project copy. Keep the existing native Studio asset available for its current uses.
- The project controller still owns movement and jump displacement. In-place clips animate the imported rig through AdaScene's existing skeletal playback, with brief transitions between locomotion states. Expose the existing playback component where the browser loads and validates projects so the controller can select clips without recreating the model or embedding keyframe data in AdaScript. An animation must never move the character root a second time.
- Keep movement camera-relative, normalize diagonal input, and preserve the existing floor-respawn and Edit/Play ownership. Continue to accept existing starter snapshots with their original bound inputs and asset files. Do not silently rewrite saved projects, imported ZIPs, other templates, or native project behavior.
- Investigate motion smoothness with the real WebAssembly Player. Compare several steady samples of idle, walking and running at ordinary and high backing resolutions. Record frame intervals and long frames as well as mean frame rate. Attribute any slowdown to a reproducible resource or update path before modifying that path. Prefer an optimization scoped to this starter when the cause is scene content, with the avatar, sky, readable floor and visible grounding cue preserved.

## Acceptance criteria

1. In a new starter, release all controls, walk, hold Shift to run, release Shift to walk, and stop. Record recognizable idle, walk and run poses and their transitions during a real browser Play session. A run covers more ground than a walk over the same elapsed time. Changing direction, diagonals and camera rotation preserve the existing movement contract.
2. Jump, land, walk off the floor, leave the game view with controls held, and restart. In each case input, camera, spawn and animation state recover as described above.
3. Inspect the new project files. Save and reopen the project and exercise a ZIP round-trip with the bundled animations and original scene asset references. Open an existing 3D project and the 2D and Valley starters through their normal paths.
4. Compare frame timing with the initial release on the same browser, graphics adapter, backing resolution and movement sequence. For each confirmed performance regression, retain the reproduction, the measured improvement and the visual verification. Verify that animated walking and running avoid a repeatable frame-pacing regression on the normal preview configuration, and record any backend or resolution where the original report cannot be reproduced.
5. Update [Studio Web](../../Editor/Documentation/StudioWeb.md) where it describes the starter, advertise Shift alongside the existing controls in both interface languages, and verify offline guide discovery and the creation and Play examples.
