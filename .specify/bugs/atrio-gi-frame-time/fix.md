# Dynamic lighting and opaque shading

The scheduler stores its per-brick state at the same linear address as the wrapping volume. A wrap resets radiance history and cooldowns. Candidates already selected through fresh composition do not consume the priority budget twice. The single pass over occupied slots maintains a bounded nearest prefix with deterministic storage-order ties and tracks the nearest occupied slot for the existing bounce diagnostic.

Field invalidation and assignment share the same clipped influence range. Assigning a placement visits the smaller of the affected volume and the selected bricks of its level. The order of mesh contributions stays unchanged. Per-view state is mutated directly through dictionary subscripts.

Only atmosphere shells require fragment depth for the far-depth override. Ordinary PBR draws use raster depth, allowing early depth rejection. Variant fallback and the web prelink list retain the shell variant. Resolution, cache refresh limits, spatial reach, shadow sample counts and GI history weights are unchanged.

The Windows game viewport bounds its pending frames just like the editor viewport. When no texture is available, the coordinator defers extraction after the previous render has joined. Material time still advances and the simulation continues handling input, while the last camera's GI fields, temporal buffers and shadow data survive the skipped tick. Windows drops minimized windows from UI drawing and restores only the ones it suspended.

Placement collection lazily builds the set of previously visible entities only for the hysteresis band. When Dispatch is available on native targets, large source arrays with finite camera bounds split into at most eight contiguous ranges of at least 8,192 entries. The broad phase reads bounds concurrently, then concatenates survivor indices in source order. The exact radius, multi-camera and instance-level checks stay the same. Workers never touch the shared material cache.

The four full-resolution distance volumes for surfaces that contribute light without occluding it are optional. Until needed, they share one unused 3D binding, the material pass samples the blocking distance in both slots and the composition pass omits the second store. On first use, clear the additional field without touching the old blocking distances. Keep it until the view is released. Report the allocated volume sizes.

The companion SAGA change pipelines Vulkan submissions on the same queue and defers resource retirement through fence completion. It is an independent local dependency selected with ADAENGINE_SAGA_PACKAGE_PATH. The normal upstream package pin remains unchanged.

The guided probe trace reduces the bounce and sky weights over the workgroup. Each 2×2 block chooses its own first upper direction for shared rays. A direction counts higher priorities and uses the prefix of allocated counts to write its rays in the original order. No-history probes keep the cosine allocation. Projection reduces the four L1 coefficient vectors in six paired rounds, with all lanes participating even on an empty tile. Parallel sums can round differently near a weight threshold.

The opaque and shadow vertex stages bypass palette multiplication for the unskinned sentinel. Shadow projection applies the model matrix to the position first, matching the main pass. The primary contact trace skips back-facing surfaces without clearcoat and receivers in full map shadow, except where field visibility can still contribute. Local lights and the distance-field diagnostic keep their existing rules.

The editor and game share a UI render world. Each camera used to replace its glass capture texture with the window dimensions even when no batch would sample glass. UIRenderNode now requests the texture immediately before the glass blit, including for a window overlay. GlassBackgroundTexture keeps one spare for alternating sizes. The key includes physical dimensions and display scale. Neither the sampled region nor the rendering order changes.

During Window Play the idle 3D editing viewport can reuse its last texture once the temporal effects settle for 500 ms. Camera, tools, selection, content and viewport changes invalidate reuse. The game continues to render. Shader animation in the inactive editing preview can pause until the next invalidation. The Windows session receives progress only when the child has completed new frames. Expired progress releases reuse even if the child has not exited.
