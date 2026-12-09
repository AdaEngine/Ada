# Feature Specification: Dynamic Global Illumination, Milestone 3: Screen Probe Gather and Denoising

**Feature Branch**: `014-dynamic-gi-screen-probes` (to be created from `013-dynamic-gi-surface-cache` after
approval; it builds on Milestones 1 and 2 and cannot start before that branch is merged or stacked)

**Created**: 2026-12-07

**Status**: Draft

**Input**: User request, 2026-12-07, after walking through the Milestone 2 demo: "I still see light artifacts;
I do not yet understand whether we need a denoiser." Agreed direction in the same conversation: normals from
rasterised geometry instead of depth, a denoiser, and filtering of the surface cache, as the next milestone.
Parent specification: [009-dynamic-global-illumination](../009-dynamic-global-illumination/spec.md), whose
milestone table names Milestone 3 "Screen probe gather: dynamic diffuse indirect light from surfaces, sky and
emitters". Milestone 2: [013-dynamic-gi-surface-cache](../013-dynamic-gi-surface-cache/spec.md), whose
Decision 2 ships a bounded first gather that this milestone replaces.

## Scope of this specification

Milestone 2 made indirect light visible through a simple gather: four cone traces per half-resolution pixel,
blended over frames and smoothed by one 4x4 filter, then upsampled by camera distance alone. In the demo this
shows four kinds of artifacts:

- **Noise traded for lag**: the long history that hides the noise makes light and shadows follow changes over
  many frames; a shorter one shows crawling blotches.
- **Facets and wrong edges**: the trace rebuilds normals from half-resolution depth, so spheres look faceted and
  silhouettes get dashed edges; the upsample weighs only distance, so thin objects take light from behind them.
- **Voxel blotches**: bounced light read from the surface cache shows the 0.1 to 0.4 m voxels as patches and
  stripes on walls.
- **Unshadowed reflections**: the environment's specular reflection is not dimmed where the sky is hidden, so
  glossy surfaces in closed rooms and the undersides of objects reflect the sky.

This milestone replaces the Milestone 2 gather with a gather that is designed to be filtered, and adds the
filtering, so that indirect diffuse light is stable, responsive and follows surface detail.

In scope:

- **Screen probes**: indirect light is gathered at probes placed on the visible surfaces, a few per 16x16
  pixels, each tracing many rays through the scene field and the surface cache, and interpolated to every pixel
  with its own surface normal.
- **Rasterised normals** for probe placement and per-pixel integration, instead of normals rebuilt from depth.
- **Denoising**: temporal accumulation with history validation, and edge-aware spatial filtering between
  probes.
- **Filtered cache lookups**, so that bounced light does not show voxel patches.
- **Occlusion of environment reflections** by the gathered visibility.
- The decision about the sun's field shadow next to shadow maps (Decision 5), which Milestone 2 left open.
- Status and a debug view for the probes.

Not in scope:

- Reflections of the scene (Milestone 4). Only the existing environment reflection is dimmed here.
- Hardware ray tracing, quality levels, Studio controls and defaults for new projects (Milestone 5).
- Per-object motion vectors for the gather. History follows the camera; moving objects are handled by history
  rejection (Decision 4).
- Indirect light on blended (transparent) surfaces beyond what Milestone 2 provides.

"Lumen" describes the inspiration only. No part of this milestone claims parity with it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Indirect light is clean on a still view (Priority: P1)

A developer walks through a lit interior and stops. Walls, floors and ceilings show smooth bounced light and sky
light, without crawling blotches, stripes or patches the size of the cache's voxels.

**Why this priority**: It is what the user saw first in the demo; noisy indirect light makes the feature look
broken regardless of its accuracy.

**Independent Test**: Render the Milestone 2 room fixtures and the demo's two halls with a still camera and
measure frame-to-frame and neighbouring-pixel variation of the indirect light.

**Acceptance Scenarios**:

1. **Given** a still camera in a room lit by a sun patch, **When** 60 frames have settled, **Then** the indirect
   light of each pixel on the flat walls changes by less than SC-305's limit from frame to frame.
2. **Given** the same view, **Then** along a row of pixels on a flat wall the indirect light has no step larger
   than SC-305's limit.
3. **Given** a wall lit only by light bounced from a coloured surface, **Then** no patch of the cache voxel size is
   visible: the variation along the wall stays within the same limit.

---

### User Story 2 - Light and shadow follow changes promptly (Priority: P1)

A developer opens a door, moves a lamp or drops a box. The indirect light and sky light around the change
update within a few frames, without ghost light or ghost shadows trailing behind.

**Why this priority**: Milestone 2 hides noise with a long history; the denoiser must remove the noise without
that lag, or the dynamic method loses its purpose.

**Independent Test**: In the room fixtures, remove and return the roof, move an occluder, and move a light;
measure how many frames the visible result takes to settle.

**Acceptance Scenarios**:

1. **Given** a settled room, **When** the roof is removed or returned, **Then** the screen's sky light reaches 90%
   of its settled change within SC-306's frame count, and the indirect light keeps up with the surface cache.
2. **Given** a box moving across a lit floor, **Then** the floor behind it does not keep its darkened sky light
   for longer than SC-306's frame count.
3. **Given** a camera that turns quickly, **Then** surfaces that come into view show plausible light within
   SC-306's frame count and no light from the surfaces they replaced on screen.

---

### User Story 3 - Indirect light follows surface detail (Priority: P1)

Spheres, curved meshes and normal-mapped surfaces are shaded smoothly by indirect light, thin objects in
front of bright backgrounds keep their own light at their edges, and the undersides of objects resting on a
floor stay dark.

**Why this priority**: Faceted spheres, dashed silhouettes and bright edges under objects were the most visible
defects in the demo after the noise.

**Independent Test**: Render a sphere and a normal-mapped panel in the room fixtures and a thin column in front
of a lit wall; inspect pixel rows across them.

**Acceptance Scenarios**:

1. **Given** a sphere in a lit room, **Then** its indirect light varies smoothly over the surface: no step between
   neighbouring pixels exceeds SC-308's limit.
2. **Given** a normal-mapped wall, **Then** its indirect light shows the bumps of the normal map.
3. **Given** a thin column in front of a brighter wall, **Then** the column's pixels within two pixels of its
   silhouette take at most SC-307's share of the wall's light.
4. **Given** a ball resting on a thin floor, **Then** its underside receives no sky light (Milestone 2's
   `ballOnThinFloor` keeps passing).

---

### User Story 4 - Glossy surfaces stop reflecting a hidden sky (Priority: P2)

A glossy floor in a closed room no longer reflects the sky environment; it reflects at most what the open
parts of the scene let through.

**Why this priority**: It is a visible error in enclosed scenes today, and the gathered visibility makes the fix
cheap; full scene reflections remain Milestone 4.

**Independent Test**: Render a glossy floor in the closed and the open room.

**Acceptance Scenarios**:

1. **Given** the closed room with a glossy floor, **When** the method is dynamic, **Then** the floor's environment
   reflection is at most 10% of the one in the open room.
2. **Given** the method off, **Then** the reflection is unchanged.

---

### User Story 5 - Existing projects look as before (Priority: P1)

Projects and cameras that do not use the dynamic method render exactly as before, and the dynamic method keeps
working with temporal upscaling and with every Milestone 2 option.

**Independent Test**: Existing golden scenes; the Milestone 1 and 2 GPU suites; a dynamic camera with temporal
upscaling.

**Acceptance Scenarios**:

1. **Given** a camera with the method off, **Then** golden frames are unchanged.
2. **Given** a dynamic camera with temporal upscaling at render scale 0.75, **Then** the acceptance scenarios of
   Stories 1 to 3 hold at that render resolution.

---

### User Story 6 - The developer can see the probes (Priority: P2)

A developer debugging a dark corner turns on a debug view that shows where the probes are and what light they
gathered, and reads the probe counts in the status.

**Independent Test**: Enable the view in a room fixture and check pixels and status fields.

**Acceptance Scenarios**:

1. **Given** the probe view, **Then** probe positions are marked and coloured by their gathered light.
2. **Given** a view with depth discontinuities, **Then** the status reports how many extra probes were placed
   where the regular grid could not serve its pixels.

### Edge Cases

- Sky pixels, the far plane and pixels outside the field's range: no probes; pixels outside the range fall back
  to the Milestone 1 behaviour beyond the range.
- Very thin geometry and silhouettes: a pixel whose nearby probes all lie on other surfaces gets an extra probe
  or, when the budget is spent, the nearest valid probe; it never takes light from a surface behind it.
- Camera cuts and teleports: history is dropped, and the first frame after the cut is noisier, not wrong.
- Fast camera rotation without motion vectors: history is reprojected with camera matrices and rejected where
  depth or normal disagree.
- Moving objects: their probes are rejected from history when their depth disagrees, so they are noisier for a
  few frames rather than trailing.
- Temporal upscaling and dynamic resolution: probes follow the render resolution; budgets are stated at the
  reference resolution.
- Rasterisation rate maps and unsupported devices: the same fallback and status as Milestone 2.
- Blended surfaces: keep the Milestone 2 behaviour.
- Emissive surfaces near the camera: probes see them through the cache; very small emitters may be missed by
  rays and stay a documented limitation.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-301**: In dynamic mode the indirect diffuse light and the sky visibility of opaque pixels MUST come from
  screen probes placed on visible surfaces, replacing the Milestone 2 per-pixel gather.
- **FR-302**: Probe placement and the integration of probe light at a pixel MUST use surface normals from the
  rasterised geometry; integration MUST use the pixel's shading normal, including its normal map.
- **FR-303**: Probes MUST be placed on a regular screen grid and, where a pixel's grid probes lie on other
  surfaces (depth or normal disagree), on extra probes up to a fixed budget per frame.
- **FR-304**: Each probe MUST trace its rays through the scene field and the surface cache, and MUST distribute
  them by the light it saw in earlier frames, so that bright directions get more rays.
- **FR-305**: Probe light MUST be accumulated over frames with history that is validated against depth and
  normal and clamped to the range of the current frame's neighbourhood, so that changes appear within SC-306.
- **FR-306**: Probe light MUST be filtered between neighbouring probes with weights that respect depth, surface
  plane and normal, so that light does not cross silhouettes.
- **FR-307**: A pixel MUST interpolate only probes that lie on its own surface within a plane-distance tolerance;
  it MUST NOT take light from a probe on a surface behind or in front of it.
- **FR-308**: Light read from the surface cache by probe rays MUST be filtered over neighbouring cache voxels of
  the same surface, so that voxel-sized patches do not appear in the image.
- **FR-309**: In dynamic mode, the environment's specular reflection on opaque pixels MUST be dimmed by the
  visibility that the probes gathered in the reflection direction's hemisphere.
- **FR-310**: The sun's field visibility MUST follow Decision 5.
- **FR-311**: With the method off, rendering MUST be unchanged, and no probe resources MUST be allocated.
- **FR-312**: The status MUST report the regular and extra probe counts, the share of probes whose history was
  rejected in the last frame, and the probe memory; a new debug view MUST show probe positions and their light.
- **FR-313**: All Milestone 1 and Milestone 2 acceptance scenarios MUST keep passing, including the room, sun
  patch, colour bleeding, emitter, closing-roof and ball-on-thin-floor checks.

### Key Entities

- **Screen probe**: a point on a visible surface with its normal and depth, holding the light that arrives over
  its hemisphere at a small angular resolution, and its history.
- **Probe grid**: one regular probe per screen tile plus extra probes where the tile's probe does not represent
  its pixels.
- **Probe history**: the accumulated probe light of earlier frames, reprojected with the camera and validated by
  depth and normal.
- **Integration**: per pixel, the weighted sum of the probes on its surface, evaluated with the pixel's shading
  normal.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-301**: All acceptance scenarios pass with rendered pixels on every platform claimed as supported.
- **SC-302**: Existing golden scenes are unchanged with the method off.
- **SC-303**: On the reference GPU (NVIDIA RTX 4070, 1920x1080, release build), the dynamic method costs at most
  4.5 ms of median GPU time in total in the Milestone 2 benchmark scene. Milestone 2 costs 2.3 to 2.8 ms there;
  the probes replace its gather.
- **SC-304**: Milestone 3 adds at most 64 MiB of GPU memory for one view at 1920x1080 to Milestone 2's 194 MiB.
- **SC-305**: On flat walls of the room fixtures with a still camera, after 60 frames, the indirect light of a
  pixel changes by at most 2% of its value plus one step of the 8-bit image between frames, and neighbouring pixels
  four apart along a row differ by at most 0.02 in the sky visibility debug view (Milestone 1's limit is 0.03).
  With temporal upscaling (US5.2) the probes move with the jittered image, so a pixel may change by one more step of
  the 8-bit image. (Amended 2026-12-09 by the human at the Phase 8 gate: at render scale 0.75 one wall pixel of about
  3,700 changed by 0.00055 more than 2% plus one step.)
- **SC-306**: After the roof is removed or returned, or an occluder moves, the screen's sky light reaches 90% of
  its settled change within 6 frames, and the sun's field visibility within 4 frames (Milestone 2's closing-roof
  check allows 10). The screen's indirect light adds no delay of its own: within the same 6 frames it makes at least
  the share of its settled change that the surface cache it reads has made. (Amended 2026-12-09 by the human at the
  Phase 5 gate: the surface cache of Milestone 2 makes 11% and 32% of the roof change in 6 frames, so 90% of the
  indirect light is out of this milestone's reach.)
- **SC-307**: At the silhouette of a thin column in front of a wall at least four times brighter, pixels of the
  column within two pixels of the edge take at most 10% of the difference toward the wall's indirect light.
- **SC-308**: On a sphere in a lit room, indirect light changes by at most 0.02 between neighbouring pixels along
  a row through its centre, outside its silhouette pixels.
- **SC-309**: A developer can enable the method, read the probe status and use the probe view by following only
  the user guide.

The target for the complete system stays at most 6 ms on the reference GPU.

## Decisions for review

Approving this specification accepts the values below. Change any of them before approval.

1. **Screen probes, not a denoiser on the current per-pixel gather.** The cheaper alternative keeps four rays per
   half-resolution pixel and adds a stronger temporal and à-trous spatial filter, reusing the path tracer's
   filter. It fixes some noise but keeps the lag-noise trade-off: four rays per pixel need many frames of
   history whatever the filter. Probes trace about 64 rays each at a few per 16x16 pixels, which is fewer rays
   in total, can aim them at bright directions, and can be filtered as a small set of points; the parent
   specification already plans them for this milestone, and Milestone 2's gather was built to be replaced.
   *Recommendation*: screen probes, with the filtering of FR-305 and FR-306 as their denoiser.
2. **Normals come from the half-resolution depth pass that the gather already rasterises.** Today the gather runs
   before the main pass, which writes the full-resolution normal buffer, so the gather rebuilds normals from
   depth. The half-resolution pass can write the geometric normal alongside depth at little cost; the main pass
   integrates the probes with its own full-resolution shading normal, which it already computes. The
   alternative, moving the gather after the main pass, would need a second lighting pass to add the result.
   *Recommendation*: write normals in the half-resolution pass; integrate in the main pass.
3. **Cache filtering at lookup.** Probe rays read the cache through a filter over neighbouring voxels of the same
   surface (FR-308). Filtering the cache in place, or raising its resolution near the camera, would also cost
   memory or refresh time. *Recommendation*: filter at lookup; revisit resolution only if the checks fail.
4. **No motion vectors for the gather.** Motion vectors exist only with temporal upscaling and are written after
   lighting. History is reprojected with the camera and rejected where depth or normal disagree, so moving
   objects show a few frames of extra noise instead of trailing light. Rendering motion vectors early for every
   dynamic camera would cost a geometry pass. *Recommendation*: camera reprojection with rejection.
5. **The sun's field shadow only where its shadow map cannot answer.** Milestone 2 requires the smaller of the
   shadow map and the field (013 FR-201), which leaves a soft fringe of the coarse field shadow around every sharp
   shadow-map shadow. The alternative keeps that rule. *Recommendation*: where the light casts shadow maps, use
   the field only beyond the cascades' range and for receivers the maps do not cover; elsewhere use the shadow map
   alone. Lights without shadow maps, including the default sun, keep the field shadow. This amends 013 FR-201.
6. **Environment reflections are dimmed now** (FR-309), using the probes' visibility, ahead of Milestone 4's scene
   reflections. *Recommendation*: include; it is small and the error is visible today.
7. **Budgets**: SC-303 and SC-304 above.
8. **First platforms**: the same as Milestones 1 and 2: Vulkan on Windows and Linux, Metal on macOS, with Windows
   the only one validated so far.

## Assumptions

- Milestone 2 is merged or this work is stacked on it; its scene field, surface cache and sun trace are the base.
- Compute passes with storage buffers and the atomic counters needed for extra probes are available on the first
  platforms; planning must prove this first, and a failure returns here.
- The existing path tracer filter and CORTAO's history clamp are internal and may be reused or adapted.
- Applications that do not select dynamic lighting keep today's behaviour.

## AdaEngine Design

### Current contract

After Milestone 2, a dynamic camera rasterises a half-resolution depth pass, traces four cones per
half-resolution pixel for sky visibility and bounced light from the surface cache, accumulates them with a
camera-reprojected history (weight 0.15) and filters them with one 4x4 depth- and normal-aware pass. The main
pass upsamples the result with weights by camera distance and adds it to diffuse light. Normals are rebuilt from
half-resolution depth. The sun's field visibility is traced per half-resolution pixel and combined with shadow
maps by the smaller value. Environment specular reflection is not attenuated. The full-resolution normal buffer
is written by the main pass, after the gather.

### Proposed ownership

| Module | Responsibility |
| --- | --- |
| AdaCorePipelines | Half-resolution normals, probe placement, probe tracing, history, filtering, integration in the main pass, reflection dimming, sun shadow rule, status and debug view |
| AdaRender | No change expected; new texture formats or atomics only if planning finds them missing |
| Editor | No new controls; the debug view list gains the probe view through the existing enum |

Proposed public surface, which the plan may refine without changing behaviour: new statistics fields on
`Render3DGlobalIlluminationStatistics` and a new `GlobalIlluminationDebugView3D` case.

### Alternatives considered

- **A denoiser on the per-pixel gather**: Decision 1.
- **A full-resolution SVGF-style filter after the main pass**: cleaner edges, but it needs the gather after the
  main pass and a second lighting pass (Decision 2), and filters four rays per pixel at much higher cost.
- **Relying on temporal upscaling to hide noise**: it is opt-in and off by default, and it adds lag of its own.
- **Raising the rays per pixel**: cost grows with pixels; probes grow with screen tiles.

### Platform constraints

Claim a platform only after its GPU pixels are validated. Headless builds compile shaders but prove nothing
about rendering.

### Validation

- GPU suites nested under `Render3DGPUTests` for the noise, response, edge, sphere, normal map, reflection and
  probe-view scenarios, with the metrics of SC-305 to SC-308 computed from rendered pixels; the Milestone 1 and 2
  suites unchanged; all through `script/validate_gpu.sh`.
- Swift Testing for probe grid sizing, budgets, status fields and settings.
- The release benchmark from `AGENTS.md` for SC-303 and SC-304, on a quiet machine.
- The walk-through demo used for Milestone 2, with before and after captures of the same poses.

### User documentation

- Article: update `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md`: how indirect light
  is gathered, the probe view and status, the sun shadow rule, the dimmed reflections, and the limits that change
  (noise, lag, facets, voxel patches).
- Example: the article's room example, rerun; before and after captures from the walk-through demo.
- Checks: DocC analysis of the article and the offline documentation check.

### Studio visuals

None. Studio controls come with Milestone 5 and need an approved rendered proposal.
