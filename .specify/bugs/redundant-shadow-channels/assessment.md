# Repeated channels in single-depth targets

- **Result**: in-contract

The directional shadow shader writes the same 32-bit depth four times. Its PCF, PCSS, fog and visibility consumers all load only the first component. A horizontal atlas of four 2048-pixel tiles therefore allocates 256 MiB of color storage, although only 64 MiB convey useful data. The separate depth/stencil attachment is needed for rasterization. The camera occlusion pass uses the same pipeline and only the red channel to build its depth pyramid.

This is a storage and bandwidth defect within the existing directional shadow contract. Keep the 32-bit floating-point precision, bindings, tiles, sampling, depth test and all scene settings unchanged. Use the single-component target already used by the local shadow and contact passes. Validate actual format and dimensions before and after resizing, shadow sampling and filtering, dynamic casters, cached tile composition and GPU occlusion. Document the changed allocation and record paired timings. Existing readbacks must respect the target format. No new rendering option is required.
