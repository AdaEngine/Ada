# Storm Pass free flight

**Feature** `052-storm-pass-flight` · **Created** 2026-12-21 · **Status** Draft for human review

## User scenarios and testing

### User story 1 · Explore the valley in Ada Studio (P1)

Open Storm Pass and find a populated 3D scene near the orange rover. Fly over the crossing to the ridge using Studio's right mouse look, WASD, E/Q and Shift. The existing [Storm Pass](../051-storm-pass/spec.md) frames guide the composition.

### User story 2 · Fly through the live showcase (P1)

Launch a separate free-flight mode of the same Swift player to see animated water, lighting, clouds, rover and ship with the original shaders. Pause independently of camera movement, reset and jump to familiar views. Close the window to exit.

## Requirements

- **FR-001** Provide a versioned Studio scene with project-relative assets derived reproducibly from Valley, rover and vessel data. Use existing Studio scene and camera tools. No editor control changes.
- **FR-002** Studio shows an editable static representation using regular materials and reduced mesh detail. Animation, weather and custom reflections belong to the live player. A panorama loses parallax. Embedding the custom pass in Studio would disrupt editor depth and selection.
- **FR-003** Add opt-in flight to the showcase with mouse look, WASD, E/Q, Shift and ridge, ford and Contact presets. Use elapsed time, limit pitch, keep the camera above terrain and release input on focus loss. Preserve directed playback, benchmarks and capture. No driving or open world.
- **FR-004** Keep the local SwiftPM engine dependency. Document entry points, keys, viewport limits and regeneration in Showcases/StormPass/README.md and Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md, linked from AdaEngine.md. Check example commands, DocC navigation and the offline guide.
- **FR-005** Limit changes to showcase assets, code, tests and guide. Validate first on Windows with installed Ada Studio and SAGA Vulkan. Preserve desktop portability. No public engine API, Solari, editor installation change or new network dependency.

## Success criteria

- **SC-001** Validate the startup scene with Studio and inspect the rendered viewport from two positions. Confirm real depth and an identifiable rover, water, terrain and ship.
- **SC-002** Build and run the live mode. Verify steering, vertical movement, faster travel, pause and reset. Inspect the ridge and crossing. Test camera math, shot isolation and unchanged command-line defaults. Check timing independently of the directed benchmark.
- **SC-003** Reopen the project and confirm the Swift package stays local. Run existing Storm Pass tests, verify example commands and guide navigation and report untested platforms separately.
