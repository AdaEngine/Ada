# Reuse unchanged mesh data when only poses and transforms change

- **Result**: in-contract

The extraction cache rebuilds every skinned render source whenever a palette changes, including materials, immutable mesh metadata and optional components with no edits. With 1000 independent animated Fox.glb models this consumes about 3.7 ms per frame on the benchmark machine. Ordinary world transforms already have a path to reuse unchanged mesh data.

Reproduce with a skinned cube and a static companion. On repeated pose and transform changes, verify that geometryBuildCount remains stable while world bounds, history, buffers and visibility remain correct. Restrict reuse to known complete journals and tracked ordinary materials. If the scene, topology or material changes, or a revision is unavailable, perform normal extraction. Keep the shader and public API unchanged.
