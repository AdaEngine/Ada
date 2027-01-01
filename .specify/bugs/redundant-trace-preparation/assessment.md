# Repeated scene preparation for ray-query commands

- **Result**: in-contract

## Reproduction

Render the SolariComparison Pica Pica and Many Lights scenes with Vulkan ray queries, world-space lighting and the portable filter. The moving robot changes transforms each frame. The 450 sources in Many Lights stay still. The extraction cache already publishes stable batch revisions in both cases.

Even after reducing redundant draw state and uploads, the render node spends 0.74 ms per frame in scene preparation for Pica Pica and 0.61 ms for Many Lights. Every update reconstructs the list of traceable parts and hashes all material inputs. Rigid transforms also cause the renderer to revisit geometry and material slots for each placement, even when it keeps all existing shading textures.

## Constraints

Keep every camera, placement, shadow flag, material, emissive triangle, texture, history key and fallback. Never trust a partial upload, an untracked change or an old camera delta. Rigid motion must still update world-space lighting and the top-level structure. Keep the current preparation path whenever reuse cannot be proven. No new public setting or rendering capability is required.

## Verification

Reproduce the repeated traversal with real moving geometry on a ray-query device. Compare the updated transforms, history digests and emitter data with an independent full preparation. Probe stationary scenes and invalidations separately. Recheck the images and paired Release timings.
