# Mesh replacement regression verification

- **Result**: verified

The hosted viewport test loads a real GLB as a mesh group with the headless
renderer on macOS. It changes the asset to a missing file and edits the position
to (2, 3, 4) in the same revision. It checks the warning, original entity and
instance geometry, then runs a spatial transform gesture and undoes it. It
restores the original source and verifies that the warning clears and the
original mesh remains installed.

Red on main at `6bad1b476` left the mesh at (0, 0, 0) and rebuilt it when
the source was restored. The identical test passed in Green and Refactor.
Coverage is for a static mesh group in the hosted viewport.
