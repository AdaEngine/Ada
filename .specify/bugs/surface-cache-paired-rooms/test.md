# Synchronize mesh field arrival in the paired panel check verification

- **Slug** — surface-cache-paired-rooms
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Measure the bare wall and the neighboring patch in the room with a light-only panel. Before synchronizing mesh field arrival, three of ten processes failed the 70 percent minimum. The shader uses the frame index to choose sampling directions, so geometry arriving on a different frame changes the samples.

## Checks performed

Windows x86_64, Swift 6.3.1, Release build. Run from a shell configured for SAGA GPU validation.

~~~sh
ADAENGINE_SWIFT_CONFIGURATION=release bash script/validate_gpu.sh
~~~

All 10 separate Vulkan runs produced the same two patch measurements to six decimal places, 0.008568 and 0.006960 (81.2%). The frame counts, sample locations, bare wall floor, covered patch maximum and adjacent patch minimum are unchanged.
