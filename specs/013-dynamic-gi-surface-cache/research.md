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
