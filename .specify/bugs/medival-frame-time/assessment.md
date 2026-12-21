# Metal Play frame stalls in Medival

- **Result**: in-contract

The fixed Valley siege (T, seed 429) at 2048 × 1400 in Release product Play
on M3 Pro completed 11.25, 11, 14 and 13.75 frames per second in four
successive four-second intervals. Freezing the simulation after three
seconds only reached 17 FPS. This is a high severity performance defect.
The SAGA trace shows a GPU wait between the final 3D composite and the UI
submission, plus a wait for every window present before the next update.
The rotating SceneView targets already opt in to delayed retirement.
Use the existing ordered retirement path for these targets on macOS,
preserve ordinary fences and resource lifetimes, and allow simulation to
overlap display work while keeping one outstanding present per window.
Exercise the production bridge with a held backend, then repeat the siege.
CPU samples also show expensive inspector inventory updates and script
garbage collection. Measure remaining bottlenecks separately.
