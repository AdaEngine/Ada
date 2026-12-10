# Feature Specification: Dynamic Global Illumination, Milestone 2: Surface Cache and Bounced Light

**Feature Branch**: `013-dynamic-gi-surface-cache` (to be created from `009-dynamic-global-illumination`
after approval; it builds on Milestone 1 and cannot start before that branch is merged or stacked)

**Created**: 2026-12-06

**Status**: Draft

**Input**: User request, 2026-12-06: "We need reflected light and dynamic reflections. The default sun lights
a closed room, which is wrong. Maybe cast shadows?" Parent specification:
[009-dynamic-global-illumination](../009-dynamic-global-illumination/spec.md), which defines the system
contract (SYS-001 to SYS-006) and the milestone order. Milestone 1 is implemented and reviewed on the
`009-dynamic-global-illumination` branch.

## Scope of this specification

Milestone 2 of the parent specification is "Surface cache: cached materials and direct light on scene
surfaces, accumulating further bounces". This document makes that concrete and adds the first visible
consumer, so that the result can be checked on rendered pixels.

In scope:

- A **surface cache**: for the surfaces near the camera, the colour, emission and surface direction of what
  is there, and the light that arrives on it directly and indirectly.
- **Shadowed direct light in the cache and in the main pass for the sun**: the traced scene field decides
  whether the sun, and other directional lights, reach a surface. This fixes the closed room that the
  default sun lights today.
- **Bounced diffuse light**: light that has reached a surface lights its neighbours, accumulating over
  frames into several bounces, and reaches the visible image.
- Status and debug views for the cache.

Not in scope (later milestones of the parent specification):

- Screen probe gather and its quality and noise work (Milestone 3). Milestone 2 ships a simple, bounded
  gather; Milestone 3 replaces it.
- Reflections of any kind (Milestone 4).
- Hardware ray tracing, skinned geometry, quality levels, Studio controls and defaults for new projects
  (Milestone 5).
- Shadows of local lights (point and spot lights) in the main pass. Local lights contribute to the cache
  and receive field visibility there; their main-pass shadows stay as they are.

"Lumen" describes the inspiration only. No part of this milestone claims parity with it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - A closed room stays dark under the sun (Priority: P1)

A developer turns on dynamic lighting. The sun, including the one the engine adds when a scene has no
authored lights, no longer reaches surfaces that a wall, ceiling or large prop hides from it, without
setting up shadow maps.

**Why this priority**: It is the bug the user reported, and it is a prerequisite for a trustworthy cache:
the cache must not store sun light that never arrived.

**Independent Test**: Render the Milestone 1 closed room with the default sun and no authored lights.

**Acceptance Scenarios**:

1. **Given** the closed room under the default sun, **When** the method is dynamic, **Then** the interior
   receives at most 5% of the sun light that an unobstructed surface receives.
2. **Given** the same room, **When** a wall is removed, **Then** a sun patch appears through the opening
   within 30 rendered frames, without a scene reload.
3. **Given** a directional light that already casts shadow maps, **Then** the final visibility is the
   smaller of the shadow map and the scene field, and no surface is lit by light that either one blocks.

### User Story 2 - Light bounces from surface to surface (Priority: P1)

A developer lights a room through a window. The lit patch on the floor now lights the walls and ceiling
around it, and a coloured wall tints its neighbours, without a lightmap or probe bake.

**Why this priority**: It is the visible result of the milestone and what the user asked for.

**Independent Test**: A room with a bright sun patch on the floor and no other light; a room with one red
wall next to white walls.

**Acceptance Scenarios**:

1. **Given** a room lit only by a sun patch on its floor, **When** the method is dynamic, **Then** a
   ceiling point that the sun cannot reach is brighter than with the method off, and its brightness
   rises monotonically over the next rendered frames to a stable value.
2. **Given** a red wall beside a white wall, **Then** a white surface within one metre of the red wall has
   a red-to-green ratio of at least 1.15 in the lit result, and 1.0 with the method off.
3. **Given** the sun patch moves because the sun rotates or a wall moves, **Then** the indirect light
   follows within 60 rendered frames, without a scene reload.
4. **Given** a closed room with surfaces of albedo 0.5 and no light inside, **Then** the total indirect
   light does not grow without bound: after 120 frames the brightness changes by less than 2% from frame to
   frame.

### User Story 3 - Emitters light their surroundings (Priority: P2)

A developer places a mesh with an emissive material, or a point or spot light, in an interior. Its light
reaches nearby surfaces and bounces, and moving it changes the lighting at runtime.

**Why this priority**: It proves that the cache follows lights and emitters, which Milestone 3 and 4
depend on, but a sky-and-sun scene is already useful without it.

**Independent Test**: A dark room with one emissive panel; the same room with a moving point light.

**Acceptance Scenarios**:

1. **Given** a dark room with an emissive panel, **Then** nearby surfaces are lit by it and the light falls
   off with distance, with the method dynamic and no other light.
2. **Given** a point light that moves, **Then** the lit region follows within 30 rendered frames.
3. **Given** an emissive mesh that moves out of range, **Then** its light disappears from the cache.

### User Story 4 - Existing projects look as before (Priority: P1)

**Why this priority**: Same rule as Milestone 1: nothing changes until a camera selects the method.

**Independent Test**: The existing golden scenes, and the Milestone 1 off path test.

**Acceptance Scenarios**:

1. **Given** the method off, **Then** no cache resources are allocated, no new GPU pass runs and the
   rendered pixels match the existing references.
2. **Given** a scene that uses Milestone 1 dynamic lighting, **When** it is rendered by this version,
   **Then** it receives the new behaviour of this specification and nothing else changes in its settings.

### User Story 5 - The developer can see what the cache holds (Priority: P2)

**Why this priority**: Bad cache content is the main source of lighting errors and is invisible in the final
image.

**Independent Test**: Select each debug view and read the status.

**Acceptance Scenarios**:

1. **Given** an active view, **When** the surface colour view is selected, **Then** it shows the cached
   colour of surfaces and excludes geometry that is opted out.
2. **Given** an active view, **When** the cache lighting view is selected, **Then** it shows the light stored
   in the cache. A further view shows the indirect light that reaches the image.
3. **Given** an active view, **Then** status reports the number of cached surface voxels, the lights that
   contribute, the lights that were left out and why, the bounce count in effect, memory and GPU time.

### Edge Cases

- A default sun in a scene with no authored lights is treated like an authored directional light; the
  behaviour must be stated in the user guide (it replaces the note in the Milestone 1 article).
- A directional light that does not cast shadow maps still gets field visibility (Decision 3).
- Surfaces far from the sun inside the field's range receive field visibility; beyond the last range level
  the sun is not occluded by the field, as the sky is not in Milestone 1.
- Light leaking at thin walls and at corners: the cache and the visibility must not light a surface through
  a wall the field represents. Walls thinner than the mesh voxel can still leak, and the limitation stays
  documented.
- Surfaces that are lit by baked lightmaps or irradiance probes receive no cached indirect light, matching
  the Milestone 1 rule that baked light is not attenuated or added twice. Screen-space GI and dynamic
  irradiance probes estimate the same light; see Decision 4.
- Blended (transparent) surfaces neither occlude nor appear in the cache; they receive cached light like
  any receiver. Alpha-tested surfaces cache their opaque colour.
- Materials: base colour factor and texture, emission and double-sided flags are cached. Anything
  view-dependent (specular, clear coat, parallax) is not.
- Skinned, morphed and terrain geometry receive indirect light but neither occlude nor appear in the cache.
- Lights: directional, point and spot lights contribute to the cache. A light over its budget is left out
  and status says so. A light that moves, changes colour or intensity, or turns off updates the cache.
- Camera travel and teleport: the cache follows the camera in the same nested ranges as the scene field;
  newly covered regions fill nearest-first and are dark (not lit by stale data) until filled.
- Energy: bounced light is attenuated by surface colour and never amplified; the accumulation is bounded
  and converges in a closed room (Story 2, scenario 4).
- Several cameras, resizing, disabling the method and destroying a view release their resources.
- Path tracing enabled on the view takes precedence, as in Milestone 1.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-201**: With the method dynamic, directional lights, including the engine's default sun, MUST be
  occluded by the scene field within its range. A light that also casts shadow maps takes the smaller of the
  two visibilities.
- **FR-202**: The surface cache MUST store, for surfaces near the camera, colour, emission, surface
  direction and light. It MUST cover the same camera-following nested ranges as the scene field, with
  coarser detail farther away.
- **FR-203**: Surface colour and emission MUST come from the mesh materials (base colour factor and
  texture, emission) and be built in the background together with the mesh field, shared by instances,
  cached between runs and rebuilt when the geometry or its material changes. Building MUST NOT block the
  frame, and a mesh without a ready cache entry MUST receive light and not contribute to it.
- **FR-204**: Direct light in the cache MUST include sun and other directional lights, point and spot lights
  and emission, each tested for visibility with the scene field.
- **FR-205**: Light stored in the cache MUST feed back into it so that several bounces accumulate over
  frames. Accumulation MUST be bounded, not amplify energy, and converge in a closed room.
- **FR-206**: The indirect light that reaches the image MUST be added to diffuse light only. Direct light
  that is already shaded, emission, specular and surfaces lit by baked lightmaps or probes MUST NOT receive
  it again.
- **FR-207**: Cache updates MUST be incremental: only regions that moved, changed or were affected by a
  changed light update, within a fixed per-frame budget, with the nearest regions first.
- **FR-208**: Objects MUST be able to opt out of the cache, and the existing occlusion opt-out
  `GlobalIlluminationOccluder3D` MUST keep its meaning for occlusion. Whether one component or two carries
  both choices is left to planning, provided an object can occlude without lighting its neighbours and the
  reverse.
- **FR-209**: Per view, status MUST additionally report cached voxels, contributing and left-out lights with
  reasons, bounce count, memory and GPU time of the cache.
- **FR-210**: Debug views MUST show the cached colour, the cached light and the indirect light that reaches
  the image, in addition to the Milestone 1 views.
- **FR-211**: All memory, light counts, per-frame update work and mesh cache size MUST be bounded, and the
  CPU work per frame MUST NOT grow with the number of instances outside the field's range. This also applies to
  the Milestone 1 code that the cache extends (see Decision 5).
- **FR-212**: The method, project default and fallback rules of Milestone 1 apply unchanged, and the
  reasons for a fallback MUST include the new requirements of this milestone, such as a device that cannot
  run the cache.

### Key Entities

- **Surface cache**: per-view, camera-following nested ranges holding colour, emission, direction and light
  near surfaces.
- **Mesh surface data**: derived, cacheable colour and emission for one geometry and its materials, built
  with its mesh distance field.
- **Light contribution**: the lights that take part in the cache in a frame, with their reasons when left
  out.
- **Indirect light**: the diffuse light gathered from the cache for each visible pixel.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-201**: All acceptance scenarios pass with rendered pixels on every platform claimed as supported.
- **SC-202**: Existing golden scenes are unchanged with the method off.
- **SC-203**: On the reference GPU (NVIDIA RTX 4070, 1920x1080, release build), Milestone 2 adds at most
  2.0 ms of median GPU time on top of Milestone 1 in the benchmark scene (one sun, four local lights, a moving
  camera and moving objects), so the dynamic method costs at most 4.0 ms in total there.
- **SC-204**: Milestone 2 uses at most 256 MiB of GPU memory for one view in the benchmark scene, in total
  with Milestone 1.
- **SC-205**: In the closed room under the sun, the interior brightness is at most 5% of an unobstructed
  surface (Story 1), and the ceiling and colour bleeding checks of Story 2 hold on the room fixtures.
- **SC-206**: With 100,000 static instances far outside the field range, the CPU time of the dynamic
  lighting nodes is at most 0.5 ms per frame on the reference machine.
- **SC-207**: A developer can enable the feature and use its new status and debug views by following only
  the user guide.

The target for the complete system stays at most 6 ms on the reference GPU.

## Decisions for review

Approving this specification accepts the values below. Change any of them before approval.

1. **Surface cache representation: a surface voxel cache, not mesh cards.** The cache is stored in the same
   nested volumes as the scene field: each voxel next to a surface holds colour, emission, direction and
   light, and mesh surface data (average colour and emission per mesh voxel) is built with the mesh field.
   It reuses Milestone 1's volumes, compute passes and update scheduling, needs no rasterisation of
   cards and works on every platform that runs Milestone 1. Its weakness is resolution: colour and light are
   as coarse as the voxels (0.1 m near the camera), so bounced light is soft and sharp colour detail does not
   appear. Mesh cards (captured orthographic views of each mesh in an atlas) give sharper surfaces and are
   what Lumen uses; they cost a card capture and atlas pass per mesh and a lot more engineering.
   *Recommendation*: voxels now; Milestone 4 may add cards for sharp mirror reflections if voxel colour
   proves too coarse there.
2. **Milestone 2 includes a first indirect light consumer.** The Milestone 1 half-resolution trace also
   returns the radiance of the cache at each hit, which is added as indirect diffuse light. It is bounded and
   noisy by design; Milestone 3 replaces it with screen probes. The alternative, a cache with debug views
   only, produces nothing visible and cannot be accepted on rendered pixels. *Recommendation*: include it.
3. **Sun shadows come from the scene field and apply to every directional light in dynamic mode.**
   Cost is one trace per pixel toward each light; the main pass takes the smaller of the shadow map and the
   field visibility. There is no per-light switch to turn the field shadow off in this milestone: a light
   that must ignore walls belongs on a camera that does not use the method. *Recommendation*: shadow all
   directional lights in dynamic mode.
4. **Screen-space GI and dynamic irradiance probes are suppressed while dynamic mode is active** for the
   camera, and status says so, because they estimate the same indirect light and would double it. Baked
   lightmaps and probes keep their surfaces as in Milestone 1. *Recommendation*: suppress.
5. **Milestone 1 CPU scaling is fixed as part of this milestone.** The review found that placement
   collection, assignment and mesh data upload scale with every instance in the scene and grow stalls when
   many unique meshes load. The surface cache adds per-frame work of the same kind, so the plan first bounds
   the existing path (cull instances to the field's range with hysteresis, detect unchanged placement sets,
   upload mesh data in ranges), then builds on it. *Recommendation*: accept; the alternative leaves two
   unbounded paths.
6. **Budgets**: SC-203, SC-204 and SC-206 above.
7. **First platforms**: the same as Milestone 1: Vulkan on Windows and Linux, Metal on macOS, with Windows
   the only one validated so far. macOS and Linux stay unclaimed until validated on hardware.

## Assumptions

- Milestone 1 is merged or this work is stacked on it. Its mesh field, scene field and sky visibility
  passes are the base.
- A volume texture with several channels per voxel and the sampled filtering used in Milestone 1 are
  available on the first platforms; planning must prove this for the colour and light volumes first, and a
  failure returns here.
- Mesh materials expose base colour and emission through the existing material types; materials that are
  custom shader graphs use their authored fallback colour and say so in status.
- Applications that do not select dynamic lighting keep today's behaviour.

## AdaEngine Design

### Current contract

After Milestone 1, a camera with `globalIllumination = .dynamic` traces sky visibility through the scene
field and attenuates only environment irradiance and flat ambient. Direct light is not attenuated: the
default sun lights surfaces that a wall hides. Directional lights can cast cascaded shadow maps when their
`castsShadows` is set, which the default sun does not. Local lights have their own shadow atlas. The static
`Environment3D.distanceField` shadows the primary sun from a pre-baked asset and stays unchanged.

### Proposed ownership

| Module | Responsibility |
| --- | --- |
| AdaAssets | Mesh surface data format, validation and cache next to the mesh field |
| AdaScene | Extraction of material colour and emission, light participation, edits |
| AdaCorePipelines | Cache volumes, light injection, bounce accumulation, sun visibility, indirect gather, status and debug views |
| Editor | No new controls; loading and saving a scene keeps the new component values |

Proposed public surface, which the plan may refine without changing behaviour: a cache opt-out (a new
component or an option on the existing occluder component), the new statistics fields on
`Render3DGlobalIlluminationStatistics`, and new `globalIlluminationDebugView` cases.

### Alternatives considered

- **Mesh cards in an atlas**: see Decision 1.
- **Screen-space-only bounce (extending SSGI)**: cannot see off-screen or hidden surfaces and would not
  follow lights outside the view.
- **Merging Milestones 2 and 3**: a quality gather with screen probes in the same change is a larger risk
  than a bounded first consumer that Milestone 3 then replaces.
- **A separate shadow system for the sun**: the scene field already exists and the cache needs the same
  visibility test.

### Platform constraints

Claim a platform only after its GPU pixels are validated. Headless builds compile shaders but prove nothing
about rendering.

### Validation

- Swift Testing for the mesh surface data and its cache (shape, bounds, damaged files), light selection and
  budgets, settings and old scenes.
- GPU suites nested under `Render3DGPUTests` for the room, sun, colour bleeding, emitter, moving light and
  convergence scenarios, and the off path, run through `script/validate_gpu.sh`.
- The release benchmark described in `AGENTS.md` for SC-203, SC-204 and SC-206, run on a quiet machine, with
  a many-instances and a many-unique-meshes case added.

### User documentation

- Article: update `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md` for sun shadows,
  bounced light, emitters, debug views, new limits, and replace the note about the default sun.
- Example: extend the room example to show a coloured wall and a sun patch, built and run before review.
- Checks: DocC generation and the offline documentation check where they apply.

### Studio visuals

None. Studio controls come with Milestone 5 and need an approved rendered proposal.
