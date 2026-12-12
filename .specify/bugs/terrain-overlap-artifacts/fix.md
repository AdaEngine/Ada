# Bug Fix: Black terrain ridges at grazing angles

- **Slug**: terrain-overlap-artifacts
- **Fixed**: 2026-12-12
- **Assessment**: ./assessment.md
- **Status**: partial

## Summary

The direct-light gate rejected fragments whose interpolated shading normals crossed the viewing horizon. The generated mesh used the fallback fully metallic material, so a diffuse-only change produced a byte-identical Play frame. A diagnostic shader confirmed that the dark Play pixels faced the light, had unoccluded direct lighting, and had no positive shading-normal view cosine.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl` | Use the finite grazing-angle limit of the isotropic Smith GGX response. Fade the base response as the shading normal points farther away, with no extension for anisotropy or sheen. Preserve the light-facing gate and guard opposing light and view directions before normalizing the halfway vector. |
| `check_ridge_capture.py` | Check the recorded screen-space ridge mask for restored sunlight. Also check the sky and bound changes across the full frame. |

## Local Verification

An unmodified Windows Vulkan Studio frame failed on all 622 ridge pixels. A private Studio copy using the final shader function restored sunlight in all 622. The Studio viewport with Height Generator open also shows the corrected ridges.

## Deviations from Assessment

A diffuse-only correction could not repair the metallic terrain. The applied change extends only the isotropic response near the view horizon. The viewport exposed a stronger grazing angle than the Play camera, so the final fade starts at a view cosine of -0.20 and ends at -0.35. The inactive owner and screen-space reflection observations are outside this repair.
