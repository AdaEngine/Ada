# Web Export Omits Flat 3D Atmosphere Variants

- **Result**: in-contract
- **Affected path**: WASM export of the built-in flat 3D shader

The flat 3D pipeline selects `ADA_ATMOSPHERE` for the atmosphere material
variant and can combine it with terrain, wireframe, or both. The browser resolves its shader
stages from the exported resource manifest. The exporter currently writes the
base, terrain, and wireframe stages but omits their atmosphere equivalents.

Export the fixed WASM player and inspect its resource manifest and files. A
complete export includes the four combinations of `ADA_ATMOSPHERE` with
`ADA_TERRAIN` and `ADA_WIREFRAME`, with each stage at the path requested by the
runtime. The fix is to add those four inputs to the existing export path.
