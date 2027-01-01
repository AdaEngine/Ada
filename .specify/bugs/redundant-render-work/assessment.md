# Avoid redundant work in the 3D renderer

- **Result**: in-contract

## Reproduction

Render the moving Pica Pica comparison scene at 1440 × 810 in a release
build with Vulkan ray queries, world-space lighting, one sample, three
interactions and all four wavelet iterations. Measure command preparation,
device submission, presentation pacing and individual GPU passes separately.
The profiling build needs extra timestamps, so also time uninstrumented runs.
In particular, inspect the repeated per-draw state preparation and the
per-pixel loops in the denoiser.

## Constraints

Keep sample counts, spacing, edge weights, history behavior, resource
lifetimes and presentation order. Preserve existing fallback paths, including
reconstruction at reduced resolutions. Compare fixed-frame captures with
the original build and repeat the moving-camera benchmark.
