# Storm Pass · Moss at the water's edge

Own this change in Showcases/StormPass. Extend FilmFrame on the chase interval, with a slow track over the shoulder and a smooth lift to the existing trajectory. Flight uses a separate raised viewpoint looking at the same wet bank. Preserve the deterministic time, camera bounds and original poses outside the transition.

Build one bounded group of irregular cushion meshes, fine shoots, leaves, chipped rocks and a small pool in Moss.swift. Anchor the patch to Valley, use a separate seed and limit submission by camera distance in StormRender. Keep the existing scan slots, offline mipmaps and two secondary passes. Sample colour and detail from Moss 003 and Lichen Rock in Scans and StormShader. Separate moss from exposed rock by orientation, local variation and moisture. Leave the static Studio export intact.

Use Swift Testing on the production camera and flight state before implementation. Verify mesh repeatability and bounds. Check seeks, playback and preset 4 on Windows SAGA Vulkan, inspect the original shots, then retime native 1440p and 4K. Record platform gaps, GPU suite and benchmark status. Document the asset origins, shot, keys and examples in the package README and linked StormPass.md, check DocC, navigation in AdaEngine.md and the Studio offline catalog. Run contribution checks and independent review.
