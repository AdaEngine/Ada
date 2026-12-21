# Compatible shadow and temporal draws

A graph mask previously ended the indexed depth group just because it had a material. Allow masks with no graph textures to use the same opt-in as the other casters. Preserve each material, pipeline, resource set, alpha test and index range.

The 3D motion pass now opts in under the regular geometry eligibility checks. In the local SAGA checkout, allow geometry with stored Depth32Float and no stencil and the motion layout with RGBA16Float plus one BGRA8Unorm reactive mask. A depth clear or a stencil clear still starts a fresh group. Existing state, read-only storage, texture alias, resource, load and store checks apply. The normal depth-stencil path still requires stored stencil. No changes to camera scale, shaders, sample counts, resolution or draw order.

Use the local SAGA checkout for these measurements. Until a dependency revision containing the companion Metal changes is selected, a clean pinned package build cannot reproduce this result.
