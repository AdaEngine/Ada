# Avoid duplicate ray traversal in the path tracing fragment shader

- **Result**: in-contract

## Reproduction

Profile Pica Pica at 1440 × 810 on Vulkan with raster first hit, one sample,
three interactions, the world-space cache and the portable denoiser. On an
RTX 4070 the fragment ray pass alone takes about 5 ms. The two mutually
exclusive camera paths call the same traversal loop at separate sites.
Both sites survive in the compiled SPIR-V, so a driver inlining the calls
can duplicate the whole loop. Triangle attribute reads also classify the
same twelve-word record at each read despite knowing each slot's role.

## Constraints

Keep primary rays, raster first hit, software traversal, ray queries, cache
updates, shadow and alpha behavior, randomness, emission, fog, material
parameters, denoiser settings and the shader interface unchanged. Check the
validated call graph, compare fixed images for both camera paths and measure
the full moving scene separately from profiling runs.
