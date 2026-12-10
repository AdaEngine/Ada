# CORTAO restores blocked sky light

- **Result**: in-contract
- **Created**: 2026-12-10
- **Severity**: medium

The contributor reported that GIWalk's closed Hall B was too bright and suspected CORTAO. At the same camera pose with the point light held still and dynamic GI enabled, enabling CORTAO brightened neutral surfaces and washed out the panel's bounce. The Windows comparison is in `.build-tools/gi-walk-shots/hall-b-ao-off.jpg` and `hall-b-ao-on-before.jpg`.

The 3D geometry pass applies the screen probes' sky visibility. When bent normals are enabled, the composite replaces part of the indirect lighting with sky irradiance sampled along the bent normal. That replacement has no screen-probe visibility, so it restores sky light blocked by the scene.

Record which views use resolved GI when the geometry pass shades them. Use scalar CORTAO occlusion on those views, as the composite does for baked lighting. A view with regular image-based lighting still uses bent normals.

A rendered closed-room regression must confirm that dynamic GI and CORTAO both run and that the room receives at most five percent of its unoccluded sky light. Run the existing bent-normal and temporal CORTAO tests with it. Verify the GIWalk room again from the same camera pose.
