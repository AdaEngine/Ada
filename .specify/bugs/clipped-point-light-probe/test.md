# Keep the moving-light samples in range verification

- **Slug** — clipped-point-light-probe
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

On Windows Vulkan, move the point light from one side of the room to the other. The original brighter patch had all 81 sampled green values at 255 in ten of ten independent runs. Four failed the twofold comparison. The readback could not distinguish additional light above white.

## Checks performed

Windows x86_64, Swift 6.3.1, Release build. Run from a shell configured for SAGA GPU validation.

~~~sh
ADAENGINE_SWIFT_CONFIGURATION=release bash script/validate_gpu.sh
~~~

After the change all 14 independent runs passed the original threshold and the added checks. The SAGA Vulkan run selected 539 tests across 89 suites. Of those, 507 passed, 32 were skipped and none failed. No reference images were replaced.
