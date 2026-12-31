# Compare ray guidance with matching geometry arrival verification

- **Slug** — screen-probe-paired-frames
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

Reproduce FR-304 with the original 48-frame sequences, unfiltered pixels and whole-frame grid. Six of twelve separate Vulkan runs failed. Eleven different image pairs were observed in the first sampled frames.

## Checks performed

Windows x86_64, Swift 6.3.1, Release build. Run from a shell configured for SAGA GPU validation.

~~~sh
ADAENGINE_SWIFT_CONFIGURATION=release bash script/validate_gpu.sh
~~~

All twelve re-runs passed. There was one distinct pair of first images. The requirement for positive variation and at least 1.5% less flicker remains intact. The paired panel test was also repeated in 6 processes after moving its setup to the shared helper and kept the same two sample values.
