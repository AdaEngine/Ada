# Avoid redundant hardware ray candidate evaluation

- **Result**: in-contract

## Reproduction

Capture a Vulkan ray query frame with opaque, single-sided meshes and no per-instance distance limit. The hardware query requests all candidate intersections. The shader then loads three positions, transforms two edges and evaluates their winding for each candidate, although the hardware already has this information. Even the existing opaque double-sided shortcut retains a general shader with unused candidate-handling code.

## Contract

Hardware traversal must respect the same material sidedness, opacity, masks and maximum visibility distance as the shader BVH. An eligible opaque ray can be resolved entirely during traversal. A changed placement must not use a previous frame's winding. Preserve the existing samples, bounces, light distribution, denoising inputs, world cache, image dimensions and fallback behavior. This is an internal execution cost issue with the current renderer.

## Checks

Compare a single-sided scene with the software reference. Exercise rigid motion, reflected transforms, mixed materials, alpha and limited visibility. Check fixed-pose captures, query timing and cold and warm pipelines separately.
