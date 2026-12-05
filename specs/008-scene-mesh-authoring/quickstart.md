# Acceptance Walkthrough

1. Import a crate and a ramp with an opening as GLB. Open an empty 3D `.ascn` and place the crate from **Meshes** on the grid.
2. Select a model, place decorative instances on the ramp, move one, erase one, and undo the erase. Save, reopen, and check the placements.
3. Set the ramp's **Static Collision** to **Mesh triangles** and enable its overlay. In Play and native export, verify a dynamic body rests on the ramp and falls through the opening.
4. Insert the source scene twice into another `.ascn`, move and rotate one instance, and verify both drawing and collision. Open an existing terrain scene as a compatibility check.
