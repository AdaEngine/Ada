# Requirements and task coverage

- **Result**: ready

T001 and T005 cover FR-004 to FR-006 and SC-002/003. T002 to T004 cover FR-001 to FR-003 and SC-001/004. T006 and T007 cover the guide, examples and validation. The new fields are optional for existing meshes. Preserve unrelated work through a scoped checkout. No unresolved design conflict. The approved suit revision supersedes the earlier gold preview.

## Implementation evidence

- The WebUI regression run passed 402 tests, including malformed image, duplicate filename, ZIP, undo, validation, starter and generated adventure cases. Both catalogs and offline articles were checked. The original PNG files remain byte-for-byte identical. The notice has whitespace normalized.
- Chrome on Windows rendered the inspector at desktop and 360 px widths. Tests used English and Russian, mouse, keyboard and emulated touch, focus restoration, invalid repeat, a failed fetch with retry, removal and undo. These checks cover local editable projects. Shared scene writes disable the control.
- The release WASM player rendered Light 02 and Orange 06 after ZIP round trip. With an instrumented temporary controller, height remained zero at 40 units and the character fell beyond 52 before returning to the origin. The model retains four animation clips.
- Editor comparisons at 6, 22 and 55 showed shadow pixels at each distance against the same view with casting disabled. At 55 units the character and its shadow occupy few pixels. A 1220 × 545 viewport used a matching physical canvas at 1×. At 1.5×, 813.33 × 363.33 CSS pixels corresponded to a 1219 × 544 canvas in the fixture.
- Two paired Chrome runs alternated ordering on one WebGPU build. For 120 presented frame intervals per sample, the old editor orbit medians were 20.9 and 21.0 ms with p95 34.8 ms. New orbit medians were 14.0 and 20.8 ms with p95 21.0 and 34.8 ms. Shadow-disabled controls measured 14.0 and 20.9 ms median and p95 in both runs. Walking measured about 14 ms median and 21 ms p95 on both versions. A slower initial separate run did not reproduce consistently. These are browser frame intervals on one machine.
- The task list tracks work performed. The runner report and independent review determine validation status. The native editor dependency check is separate from the browser build.
