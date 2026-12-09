# Research and decisions

Facts come from the sources of the `009-dynamic-global-illumination` branch on 2026-12-06.

## R1. Formats

- **Fact**: `PixelFormat` offers `rgba8`, `rgba_16f`, `rgba_32f` and `r32f`. There are no packed 11/10-bit formats.
- **Decision**: per level, a `rgba_16f` radiance volume written twice per frame cycle (ping-pong, 64 MiB each),
  a `rgba8` albedo volume (32 MiB) and a `rgba8` emission volume (32 MiB, HDR through a shared exponent in the
  alpha channel). Volumes: 192 MiB. With Milestone 1 (50.8 MiB) and the indirect target of R5 (about 12 MiB at 1080p) the total is about 255 MiB, under the 256 MiB limit with less than 1% margin.
- **Fallback**: dropping the cache of level 3 (the coarsest) saves 48 MiB but contradicts FR-202, which asks for the same ranges as the scene field, so it needs the human's decision. Lower precision of the emission volume is the first alternative to try.
- **Unverified**: storage writes and linear sampling of `rgba_16f` volumes through AdaRender on Vulkan. Phase 2 proves it.

## R2. Surface colour from materials

- **Fact**: `Texture2D` keeps only a CPU alpha when it uploads an image, not its colour. `PBRMaterial` has a base
  colour factor and texture, an emissive factor and texture and `emissiveStrength`.
- **Decision**: capture a small CPU colour thumbnail (at most 16x16, averaged) when an image is uploaded, next to
  the alpha, and sample it at the interpolated UV of the nearest surface point when building mesh surface data.
  A texture without a thumbnail (render target, GPU-only) contributes only its factor, and status counts them.
- **Rationale**: voxel-level colour variation was promised in the specification; a per-part constant would be
  simpler but loses it. Bounced light is low-frequency, so 16x16 is enough.
- **Alternative**: GPU readback of textures. Rejected: asynchronous, platform-specific, and unbounded work.

## R3. Mesh surface data

- **Decision**: a second grid per mesh at at most 32 voxels along the longest side, holding `rgba8` colour and
  `rgba8` emission, built with the mesh field from the same nearest-triangle query, stored in the same cache file
  family and shared by instances. About 262 KB per mesh at the maximum, so 16 MiB holds 64 large meshes.
- **Alternatives**: the full 64-voxel grid of the mesh field (four times the memory for little gain); per-triangle
  colour (unbounded).

## R4. Injection and bounce accumulation

- **Decision**: a compute pass visits a bounded number of bricks per frame, nearest first and dirty first. A
  voxel is a surface voxel when its distance is within one voxel. Its direction is the normalised gradient of the
  distance. Outgoing light = albedo x (direct + indirect) + emission. Direct light sums directional and local
  lights times a field visibility trace. Indirect light is a cosine-weighted gather of the previous frame's
  radiance volume along cones through the field. The new value is blended with the old one.
- **Convergence**: the gather averages incoming light and multiplies by albedo at most 1, so the series is
  bounded; one bounce is added per refresh of a brick, so several bounces appear over frames.
- **Alternatives**: card rasterisation (rejected, Decision 1 of the specification); a separate voxel list for
  surface voxels only (more code, saves little because untouched bricks are skipped anyway).

## R5. Indirect light in the image

- **Decision**: the half-resolution trace of Milestone 1 also accumulates, along the same cones, the radiance of
  the volume where a cone stops at a surface, plus the sky. A second `rgba_16f` target carries it, with its own
  history and the same 4x4 filter. The main pass adds it times albedo to diffuse light only.
- **Rationale**: no new pass count at the trace and reuse of the existing history and filter.
- **Risk**: noise is higher than the visibility estimate because radiance varies more than visibility.
  Mitigation: the filter and a firefly clamp; Milestone 3 replaces the gather.

## R6. Sun shadows

- **Decision**: a full-resolution single cone trace toward each of at most four directional lights in the main
  pass shader, reading the existing level volumes. Visibility is multiplied with the shadow map visibility using
  `min`. The default sun uses the same path.
- **Fallback**: if the cost is over budget, trace at half resolution from the depth prepass and upsample with a
  bilateral filter. This is the Phase 5 gate.
- **Rationale**: sun edges need full resolution; the traced range is bounded by the field.

## R7. Suppression of other indirect light

- **Decision**: while a view is dynamic, screen-space GI and dynamic irradiance probes are skipped for that
  camera and status reports `suppressed`. Surfaces lit by baked lightmaps or probes keep them and receive no
  cached indirect light (FR-206).

## R8. CPU scaling of the Milestone 1 path

- **Findings** (independent review of Milestone 1): `OccluderPlacement3D.collect` expands every instance every
  frame; assignment iterates all instances and levels; any dirty brick re-uploads all instances; every field
  completion repacks and uploads up to 64 MiB.
- **Decision**: (1) collect against the field range of the view plus a hysteresis margin (25% of the outermost
  level) and keep a field alive for 120 frames after its last placement left the range; (2) a placement-set
  revision on the extracted sources so that an unchanged set skips resolve and assignment; (3) mesh data is
  appended into slots and uploaded in ranges, releasing slots to a free list instead of repacking;
  (4) only changed instances are uploaded.
- **Interaction with several views**: resolution is the union over views of the frame, computed once per frame.

## R9. Geometry that lights its neighbours without blocking light (convergence task T034)

- **Finding**: Milestone 1 keeps a non-occluder out of the scene field, and the cache finds its surfaces through that
  field, so the reverse case of FR-208 cannot work with one distance per voxel.
- **Decision**: next to the `r32f` volume of each level, which keeps the distance to the geometry that blocks light,
  a second `r32f` volume holds the distance to the geometry that lights its neighbours without blocking light. The
  composition writes both in the same dispatch. Shadows and visibility (the sun, the other directional lights, the sky
  cones, the direct light of the cache) read the first only. The cache finds its surfaces, normals and clearance in
  either. A gather ray (the cache rays and the sky cones) ends at the first surface that blocks light; the first
  light-only surface it meets adds its light and lets the ray go on. The traces read the second volume only while the
  field holds such geometry, so a scene without it traces exactly as before.
- **Default (human decisions, 2026-12-08)**: `contributesLight` follows `isOccluder` until it is set, in code, in
  JSON or by assignment, so that a Milestone 1 non-occluder stays out of the cache, also when `isOccluder` is turned
  off after creation, as Studio does. A component saves `contributesLight` only once it is set. Terrain lights
  nothing, as it blocks nothing.
- **Energy (human decision, 2026-12-08, after the independent review)**: a light-only surface stores only its direct
  light and emission and gathers no bounced light. A gather ray passes it and also takes what lies behind it, so a
  bounce of its own counted that light twice: with a large light-only partition of albedo 0.9 the bounced light on the
  far wall of the white test room saturated at four times the value without it, against FR-205. Alternatives:
  scaling what lies behind a light-only surface by one minus its albedo (rejected: the sky trace already binds 16
  textures and cannot read the albedo), documenting the gain (rejected).
- **Runtime changes**: a placement whose `occludes` or `contributesLight` changes, or whose surface colours change,
  composes its bricks again, as a moved placement does.
- **Voxel kind**: the material pass marks a voxel coloured by light-only geometry with albedo alpha 0.75 (1 for
  geometry that blocks light), and the cache gathers bounced light only for the latter, so the voxel's colour and its
  kind always come from the same placement.
- **Cost**: 32 MiB more per view (the distance volumes go from 32 to 64 MiB), within SC-204. In the benchmark, which
  holds no light-only geometry, the `globalIllumination` sample grew from 2.19 to 2.48-2.49 ms, within SC-203
  (`.build-tools/gi009-perf-conv7*.log`). The sky trace binds
  16 sampled textures, the limit per stage of WebGPU; the debug views keep showing only the geometry that blocks light.
- **Alternatives**: one `rg32f` volume with both distances (measured and rejected: every trace fetches 8 bytes, and
  the `globalIllumination` sample of the benchmark grew from 2.19 to 2.89-2.97 ms in a scene without such geometry,
  `.build-tools/gi009-perf-conv6*.log`); `rgba_16f` (rejected: half precision for the occluder distance would change
  every image of Milestone 1); allocating the second volume only once such geometry appears (deferred: the composed
  bricks would have to be composed again).
