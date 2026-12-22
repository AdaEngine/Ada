# Fix — avoid repeated lighting of hidden surfaces

The camera contact pass already draws visible shadow casters using the same view projection as the material pass. In its private single-channel float texture mark only standard opaque depths with a negative sign. Shadow rays recover the magnitude. Masked materials can sample different UVs in the material pass, so a mask never proves occlusion. Shader graph, shadow maps and depth-normal outputs retain their existing depth convention.

When sky visibility is active, skip shading behind a reliable opaque depth after taking derivatives and checking face and fade coverage. Leave ties within 0.000002 in device depth to the hardware. Require contact shadows and the same full viewport. Keep the existing shading path for wireframe, atmosphere and variants with no sky visibility. This uses the existing target without a new pass, resolution change or quality reduction.

No public setting, asset, serialized format, API or workflow changes. No guide change is needed.

The contact draw chooses the original unsigned shader for meshlet overrides, indirect instance lists, decals, non-PBR materials, atmosphere shells and graph materials. Their main geometry or depth can differ. The two marking variants are loaded once on demand. WebGPU exports retain the original unsigned shader because the exported set does not include these additional variants.
