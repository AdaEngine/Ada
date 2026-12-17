# Export the Atmosphere Variants of the Flat 3D Shader

The existing Web Export command now generates the vertex and fragment stages
for atmosphere alone and for atmosphere combined with terrain, wireframe,
or both. It records those stages in the same resource manifest as the other
built-in shader stages.

The comparison uses a fixed-player export before and after the change. It
checks the exact manifest names and that the files are present in the export.
