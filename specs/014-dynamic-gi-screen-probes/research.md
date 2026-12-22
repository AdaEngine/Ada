# Research: Dynamic Global Illumination, Milestone 3

Decisions that the plan rests on. Each lists what was chosen, why, and what else was considered. The current
behaviour cited here was read from the code at commit `b9a6c4ed` (Milestone 2).

## R1. Where the gather starts from

- **Current code**: `SkyVisibility3DViews` draws a half-resolution depth prepass with the contact-shadow depth
  pipeline (`ContactDepth3DPipeline`, built on `directional_shadow_3d.wesl`, one `r32f` colour target), then
  `sky_visibility_3d.wesl` rebuilds a normal per half-resolution pixel from depth differences, traces four cones
  for sky visibility and bounced light, one ray per directional light, blends each with a reprojected history and
  `sky_visibility_filter_3d.wesl` smooths them over 4x4 pixels. `flat3d.wesl` upsamples the three results with
  bilinear weights times a camera-distance match.
- **Decision**: keep the half-resolution prepass and its place before the main pass (spec Decision 2). Split the
  trace: the directional lights keep a per-pixel pass (`directional_visibility_3d.wesl`, the sun and the up to three
  additional lights, as today), and the sky and bounced light move to screen probes (R3 to R8).
- **Why**: the directional shadows need per-pixel detail that probes cannot give; the diffuse gather is what
  produces the noise and lag of the spec's scope.
- **Alternatives**: probes for the sun as well (too coarse for shadow edges); keeping the per-pixel cones and adding
  a denoiser (spec Decision 1, rejected).

## R2. Rasterised normals in the prepass

- **Current code**: the prepass shader has no normal input; it writes depth only.
- **Decision**: a new pipeline configurator, `GlobalIlluminationDepthNormal3DPipeline`, draws the same items with a
  variant of `directional_shadow_3d.wesl` (`ADA_DEPTH_NORMAL`) that reads the vertex normal (location 1), applies
  the same skinning and morphing as the position, and writes a second colour target: the world-space normal,
  octahedral-encoded, in an `rgba_16f` texture (z: the view depth for the upsample weights, w unused). Back faces of
  two-sided materials flip the normal, as the main pass does.
- **Why**: interpolated vertex normals remove the facets of spheres and the dashed silhouettes; the per-pixel
  shading normal, including normal maps, is applied later in the main pass (FR-302).
- **Alternatives**: normals from `dpdx`/`dpdy` of the position (faceted per triangle); moving the gather after the
  main pass (spec Decision 2, rejected).
- **Cost**: one extra `rgba_16f` target at half resolution (8 bytes per half-resolution pixel, 4 MiB at 1920x1080).

## R3. Probe layout

- **Decision**: one regular probe per tile of 16x16 render pixels (8x8 half-resolution pixels), placed on the valid
  pixel of the tile nearest its centre, with a per-frame offset that cycles through four positions in the central
  2x2 half-resolution pixels so that the history averages over them. Sky pixels and pixels beyond the field's
  range hold no probe. A tile without a valid pixel has no regular probe.
- **Extra probes (FR-303)**: each tile is split into four sub-tiles of 4x4 half-resolution pixels. A sub-tile whose
  central pixel gets less than 0.05 of total interpolation weight from the four nearest regular probes (R7) places
  an extra probe there, claimed with an atomic counter in a storage buffer. The budget is 50% of the tile count
  (4,080 at 1920x1080); when it is spent, further sub-tiles fall back as in R7. A tile lists at most four extra
  probes.
- **Why**: the regular grid serves flat surfaces; depth and normal discontinuities are where it fails, and those
  are bounded per tile.
- **Alternatives**: hierarchical 8x8 and 4x4 refinement (two more passes for little gain at half resolution);
  probes at every 8x8 render pixels (four times the rays).
- **Proof needed (spec assumption)**: storage-buffer atomics in compute on SAGA Vulkan. The path tracer already
  uses `atomicAdd` on a storage buffer (`path_tracing_3d.wesl`, `path_tracing_radiance_cache.wesl`), so Vulkan is
  expected to pass; Phase 1 of the plan proves it with a focused GPU test before any probe code, and a failure
  returns to the specification. Metal has no evidence in this checkout.

## R4. Probe directions and rays

- **Decision**: each probe stores radiance over the full sphere in an 8x8 octahedral map in world space (64 texels),
  so neighbouring probes with different normals can be filtered texel by texel. Texels whose direction lies below
  the probe's plane hold no rays. Each probe traces 64 rays per frame.
- **Trace**: cones through the scene field as in Milestone 2 (`cone` in `sky_visibility_3d.wesl`, moved to a shared
  module `global_illumination_trace_3d.wesl`), with the cone angle of one texel. A ray that hits a surface brings
  back the filtered cache radiance (R8); one that leaves the field's range or the sky counts as visible sky. A texel
  stores the bounced light in rgb and the visible-sky share in alpha (`rgba_16f`), and the hit distance in an `r32f`
  map for the spatial filter (R6).
- **Why**: 8,160 regular probes times 64 rays is about 0.5 million cones at 1920x1080, a quarter of the 2.1 million
  cones Milestone 2 traces per frame (four per half-resolution pixel), so the budget has room for the filters.

## R5. Guiding rays toward bright directions (FR-304)

- **Decision**: structured importance sampling per probe, after Lumen's ray refinement. The probe reads its
  history (R6) and gives each texel a weight: luminance of the history light times the cosine to the probe normal,
  plus a floor of 10% of the mean so that no direction starves. Texels whose weight is below a quarter of the mean
  give up their ray in groups of four; the brightest texels receive the freed rays as 2x2 sub-rays. Each ray is
  weighted by its solid angle, so the estimate stays unbiased. Without history (new probe, rejected history) the
  rays are cosine-distributed.
- **Why**: a sun patch or an emitter covers few texels; uniform rays find it in a few of 64 and flicker.
- **Alternative**: uniform rays with a longer history (the lag the spec removes).

## R6. Denoising: spatial, then temporal (FR-305, FR-306)

- **Spatial**: each texel of a probe is averaged with the same texel of the probes in the surrounding 3x3 tiles
  (regular and extra). Weights: the neighbour's distance to this probe's plane (zero beyond 2% of the view depth
  plus 2 cm), the agreement of the normals (`max(dot, 0)^4`), and an angle check: the neighbour's hit point, seen
  from this probe, must lie within the texel's cone, else the weight is zero, so that a neighbour on the other
  side of a wall does not leak light.
- **Temporal**: the probe's world position is reprojected with the previous camera; the four previous regular
  probes around it (and the extra probes of their tiles) that pass the same plane and normal tests give the history
  texel, weighted bilinearly. The history is clamped per texel to the minimum and maximum of the spatial 3x3
  neighbourhood of the current frame, widened by 10%. New-frame weight 0.2; 1.0 when no previous probe passes,
  which counts as a rejection (FR-312).
- **Why**: the clamp removes the trailing light that a long history leaves when a scene changes, so the history can
  stay long on a still view; 0.2 reaches 90% of a step change in 10 frames unclamped, and the clamp shortens that to
  the 6 of SC-306 because a changed neighbourhood excludes the old value.
- **Alternatives**: temporal first, then spatial (the clamp then sees noisy values and keeps more noise); an
  à-trous filter over pixels (Decision 1, rejected).
- **Order of passes**: trace, spatial filter, temporal blend with clamp, projection to L1 spherical harmonics.

## R7. Integration in the main pass (FR-302, FR-307)

- **Decision**: the filtered probe light is projected to L1 spherical harmonics per probe (radiance: 4 rgb
  coefficients; visible sky: 4 scalars) and stored in an `rgba_16f` texture of 4 texels per probe. In `flat3d.wesl`
  a pixel evaluates the four regular probes around it and the extra probes of its tile with the shading normal
  (cosine-convolved L1). Weights: bilinear on the tile grid, the plane test of R6 against the pixel's own position,
  and `max(dot(probe normal, geometric normal), 0)^2`.
- **Fallback**: when no probe passes, the pixel takes the probe of its tile or a neighbouring tile with the smallest
  plane distance among those nearer to the camera than the pixel or on its plane within four times the tolerance;
  with none, it uses visible sky 1 and no bounced light, as Milestone 1 does beyond the range. It never reads a
  probe behind its own surface.
- **Sky light**: the main pass multiplies the environment irradiance by the visible sky evaluated around the shading
  normal, as it multiplies by the scalar visibility today; changes of the environment stay immediate.
- **Why**: integrating with the shading normal shows normal maps (US3.2); L1 keeps the probe texture small and the
  main-pass cost to eight texture reads per probe.
- **Alternative**: an integration pass that writes a screen texture (loses the shading normal and needs another
  upsample).

## R8. Filtered cache lookups (FR-308)

- **Decision**: `cachedRadiance` samples the cache at the hit and at four points offset by one voxel along two
  tangents of the hit surface (from the field gradient). A sample counts only when the field there is within half
  a voxel of the surface and its coverage alpha is above 0.05, so that light from another surface is not mixed in.
  The five samples are averaged with weights 2, 1, 1, 1, 1.
- **Why**: the patches are the cache voxels themselves; averaging along the surface hides them at the cost of
  sharpness that the probes' angular resolution does not show anyway.
- **Alternatives**: filtering the cache volumes in place (a pass per level per frame and a second copy); a finer
  cache near the camera (memory). Revisit only if US1.3 fails (spec Decision 3).

## R9. The sun's field shadow (Decision 5, amends 013 FR-201)

- **Current code**: `flat3d.wesl` sets `shadowVisibility = min(shadowVisibility, adaDynamicLight().a)` wherever the
  field traces the sun.
- **Decision**: `directionalShadow` reports whether a cascade covered the receiver (inside a cascade's projection
  and before `u_CascadeSplits.z`). Where the light casts shadow maps and a cascade covers the receiver, the shadow
  map alone decides; elsewhere, and for lights without shadow maps, the field decides. Across the last cascade's
  blend band the two are mixed by the same `smoothstep`, so that no seam appears at the split.
- **Response**: the field's sun history weight stays 0.5 (SC-306: 94% after four frames).

## R10. Dimming environment reflections (FR-309)

- **Decision**: in `environmentLighting` the prefiltered reflection is multiplied by the visible sky of the probes
  evaluated around the reflection direction (cosine-convolved L1, the same evaluation as the diffuse sky), raised
  to a power that narrows it for smooth surfaces: `visibility^(1 + 2 * (1 - roughness))`, clamped to [0, 1].
  Only in dynamic mode; with the method off nothing changes.
- **Why**: the probes already hold the directional visibility; L1 is broad, so the power keeps glossy floors in
  closed rooms dark (US4.1) without darkening open scenes.
- **Alternative**: tracing a specular cone per pixel (Milestone 4's reflections).

## R11. Status without readback in the render loop (FR-312)

- **Current code**: the path tracer reports GPU counters through an asynchronous download on request
  (`PathTracing3DRenderNode.radianceCacheCounters(for:)`); the render loop performs no readback.
- **Decision**: the regular probe count, the extra-probe budget and the probe memory are known on the CPU and go
  into the statistics snapshot every frame. The extra probes placed and the probes whose history was rejected are
  counted on the GPU into a small storage buffer per view and read on request through
  `Render3DGlobalIlluminationStatistics.screenProbeCounters(for:)`.
- **Why**: the same pattern as the path tracer; a per-frame readback would stall or lag by frames anyway.

## R12. Budgets against the current Milestone 2

- **Finding**: the spec's baselines (194 MiB, 2.3 to 2.8 ms) predate Milestone 2's convergence tasks. On the
  committed code Milestone 2 holds 237.6 MiB per view and costs 2.86 to 3.53 ms in total in the benchmark scene
  (013 quickstart, Budgets).
- **Plan**: SC-303 is applied as written, at most 4.5 ms in total; SC-304 as at most 64 MiB added over the 013
  commit. Removing the Milestone 2 cones frees six half-resolution `rgba_16f` textures (about 24 MiB at
  1920x1080) and the four-cone trace. The probe data (R4, R6, R7) needs about 28 MiB for 12,240 probes with
  history (data-model.md); R2 adds 4 MiB. The human confirmed this reading on 2026-12-08.

## R13. Temporal upscaling and resolution changes

- Probes follow the render resolution (the half-resolution prepass already does); the tile grid is recomputed when
  the render size changes, and the history is dropped then, as Milestone 2 drops its screen resources. Budgets are
  stated at 1920x1080 render resolution. Camera cuts drop the history when the camera moves farther than the
  field's finest range in one frame or the projection changes.

## R14. Resolve screen-probe light before shading

The half-resolution resolve gathers L1 harmonics from the probes around each surface. It reprojects each surface
into the previous frame's jittered view projection and blends bilinear history taps that match its depth and normal.
A viewport change drops the history. The current probes bound the history so that changes in light can reach the
screen quickly. At full resolution the shading pass weights the four nearby surface samples by depth and normal
and evaluates their harmonics around the shading normal. Empty prepass samples have no weight at opaque surfaces.

Each half-resolution pixel uses four `rgba16float` texels for the light and one `rgba16float` texel for view depth
and normal. The two sets of textures add 39.55 MiB at 1920x1080. The final GPU time is measured by SC-303.
