# Storm Pass flight

- [x] T001 Verify local package resolution, repeated Studio opening and the existing player.
- [x] T002 [US2] Record Red, Green and Refactor for input, clock, terrain clearance, selection and startup options.
- [x] T003 [US2] Integrate live flight input and a shared camera snapshot into Storm Pass and inspect on Vulkan.
- [x] T004 [US1] Generate the editable scene, assets and metadata and validate editor navigation.
- [x] T005 Update the README and DocC guide, check navigation and prepare evidence for the contribution and independent review gates.

## Validation notes

On Windows with the installed Ada Studio, Main.ascn loaded eight entities. Dolly changed the relative sizes of the rover, rocks, river and vessel. Build Project exited with code 0, including the test product. Studio validation reported no metadata or layout errors. The player ran with SAGA Vulkan on an RTX 4070. Presets, pause, elevation, strafing and reset were exercised in the window. Automated checks cover rotation, accelerated motion, terrain clearance, reset, focus and time. Physical right-button dragging was unavailable through the automation driver.

All 25 showcase tests passed in Release. The native glTF importer first rejected two luminous materials and then loaded all six assets after correction. Native 1920x1080 captures at 8 and 36 seconds were byte-identical to the previous directed frames. DocC conversion with the top-level symbol graph succeeded with unrelated unresolved tutorial links. Both the root navigation and the Storm Pass article were present. The offline catalog was regenerated. macOS and Linux were not run.

The flight floor now samples the same triangles as the full valley mesh. A regression at the edge of the ridge reproduced the old eye height of 294.31 m against a required clearance of 296.46 m, then passed. A separate diagnostic run of the free camera before this clearance fix logged 2,802 Storm Pass SAGA submissions during seconds 3 through 18 at the starting ridge. This was an instrumented windowed run with the editor and compiler active. It measures submission rate only and is separate from the presentation benchmark.
