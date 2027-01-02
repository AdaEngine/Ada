# Directional depth storage verification

- **Slug** — `redundant-shadow-channels`
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Run the serialized Vulkan tests for `fourCascadeAtlasAndFarReceivers` and `shadowAtlasTracksResolutionAndCascadeCount` with the SAGA golden backend enabled. The original implementation reported RGBA32F at both 8192 × 2048 and 1536 × 512. The updated tests require R32F at both sizes and verify fourth-cascade coverage and updated draw counts.

## Checks performed

Windows x86_64, Swift 6.3.1, RTX 4070, Vulkan. Both focused tests passed twice. All 10 serialized Release tests in the native visibility, atlas and shadow cache filter passed, including cached animated casters with two and four cascades. For an independent check, the same Release scene with stationary rings and frozen animation was captured with each format at 2880 × 1620. Both PNG pairs were byte-identical.

| Animated models | SHA-256 for both captures |
| ---: | --- |
| 120 | `bb0fdcefa392e6c6d8e609dabfd182764be1904fc9f01613e87f3b7154215367` |
| 2,000 | `ac4bbeda79fae5182c8b0a4c9b7659fb53df7f4d310cbfab4ef0c979c1b00a20` |

This checks precision and sampling at fixed poses. Frame times are measured separately with animation running.
