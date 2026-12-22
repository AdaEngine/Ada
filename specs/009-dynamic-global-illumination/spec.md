# Feature Specification: Dynamic Global Illumination and Reflections

**Feature Branch**: `009-dynamic-global-illumination`

**Created**: 2026-12-05

**Status**: Draft

**Input**: User description: "I want a system like Unreal Engine's Lumen." Agreed direction: software
tracing of distance fields as the base, hardware ray tracing as a later accelerator, enabled by default
in new projects only.

## Scope of this specification

This specification has two parts.

- **System contract**: the target behavior and delivery order of dynamic global illumination (GI) and
  reflections. It is a direction, not permission to implement every milestone.
- **Milestone 1**: the only part that approval of this specification authorizes. Each later milestone
  gets its own specification and approval.

| Milestone | Delivers |
| --- | --- |
| 1 | Scene distance fields, lighting method selection, status and debug views, dynamic sky visibility |
| 2 | Surface cache: cached materials and direct light on scene surfaces, accumulating further bounces |
| 3 | Screen probe gather: dynamic diffuse indirect light from surfaces, sky and emitters |
| 4 | Dynamic reflections on the same scene representation |
| 5 | Hardware ray tracing path, skinned geometry, quality levels, Studio controls, default in new projects |

"Lumen" describes the inspiration only. It is not the name of this feature, and no milestone claims
parity with it. The name here is unrelated to the existing
[dynamic irradiance probes](../../Documentation/DynamicGI.md), which relight cached static paths.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Interiors stop being lit by a hidden sky (Priority: P1)

A developer turns on dynamic lighting for a camera. Sky light now reaches only the surfaces that can see
the sky, and follows when walls, doors and large props move. No lightmap or probe bake is needed.

**Why this priority**: It is the first visible lighting result and proves the scene representation that
every later milestone depends on.

**Independent Test**: Render a closed room with one removable wall, under a bright sky and no other light.

**Acceptance Scenarios**:

1. **Given** a closed room, **When** the method is dynamic, **Then** the interior receives at most 5% of
   the sky light that an unobstructed surface receives.
2. **Given** the same room, **When** a wall is removed or moved aside, **Then** the interior settles to
   the new lighting within 30 rendered frames, without a scene reload.
3. **Given** a camera that travels across a scene larger than the covered range, **Then** lighting near
   the camera stays correct and no frame exceeds twice the median frame time because of field updates.

### User Story 2 - Existing projects look as before (Priority: P1)

A developer upgrades the engine. Scenes render as they did, and pay nothing for the new system until
they select it.

**Why this priority**: Default settings must preserve existing scenes
([ADR-0027](../../Documentation/ArchitectureDecisions/0027-3d-rendering-pipeline-gap-roadmap.md)).

**Independent Test**: Render the existing golden scenes before and after the change.

**Acceptance Scenarios**:

1. **Given** a scene saved by an earlier version, **When** it is loaded, **Then** its method resolves to
   off and the rendered pixels match the existing references.
2. **Given** the method is off, **Then** no distance field resources are allocated and no new GPU pass runs.

### User Story 3 - The developer can see what is running (Priority: P2)

A developer can tell whether dynamic lighting is active, why it fell back, what it costs, and what the
scene representation contains.

**Why this priority**: Missing or coarse geometry in the representation is the main source of lighting
errors, and it is invisible in the final image.

**Independent Test**: Request the method on a supported and an unsupported configuration and read status.

**Acceptance Scenarios**:

1. **Given** an unsupported backend, **When** the method is dynamic, **Then** the view renders with the
   ordinary lighting and reports a readable reason.
2. **Given** an active view, **When** the distance field debug view is selected, **Then** it shows the
   traced representation, and geometry that is excluded is visibly absent.
3. **Given** a mesh whose field is still being built, **Then** the view keeps rendering, reports the
   pending count, and includes the mesh once it is ready.

### Edge Cases

- Walls thinner than the field resolution: they are thickened conservatively so they still block, and the
  minimum represented thickness is documented per range level.
- Open, self-intersecting or non-watertight meshes: they build a usable two-sided field or report why not.
- Non-uniform scale, mirrored transforms and instances of one mesh.
- Meshes added, removed, hidden or edited at runtime; the stale field must not remain.
- Alpha-tested meshes occlude as solid geometry, so foliage and grilles can over-occlude until they opt
  out. Blended surfaces do not occlude in Milestone 1.
- Blended surfaces keep unattenuated sky light in Milestone 1.
- The scene exceeds a memory or object budget: the most distant objects are dropped and status reports it.
- Several cameras, resizing, disabling the method and destroying a view release their resources.
- A corrupted or oversized cached field file is rejected with a reason and rebuilt, never trusted.
- Path tracing enabled on the same view takes precedence; dynamic lighting does not run.

## Requirements *(mandatory)*

### Functional Requirements: system contract

- **SYS-001**: Indirect light and reflections MUST respond at runtime to moved lights, geometry, emitters
  and sky without an offline bake.
- **SYS-002**: The base path MUST work without ray tracing hardware. Hardware tracing is an accelerator
  with the same lighting meaning.
- **SYS-003**: A project MUST be able to choose a default lighting method, and a camera MUST be able to
  override it, including turning it off.
- **SYS-004**: Once Milestone 5 is complete, newly created projects MUST default to dynamic lighting.
  Existing projects and scenes MUST stay unchanged until their owner opts in.
- **SYS-005**: Unsupported configurations MUST keep ordinary lighting and say why.
- **SYS-006**: The existing path tracer remains a separate, selectable reference mode.

### Functional Requirements: Milestone 1

- **FR-001**: A camera environment MUST offer the methods *project default*, *off* and *dynamic*. A
  missing value means *project default*, and a missing project default means *off*.
- **FR-002**: An application MUST be able to set the project default in code. Studio project settings and
  inspector controls are not part of this milestone.
- **FR-003**: Opaque and alpha-tested static meshes MUST be represented, including imported meshes and
  meshes authored or combined in the editor or at runtime. Skinned, morphed and terrain geometry receive
  the lighting but do not occlude.
- **FR-004**: Each mesh field MUST be built once per distinct geometry, shared by its instances, cached
  between runs and rebuilt when the geometry changes.
- **FR-005**: Field building MUST NOT block the frame. A view MUST render while fields are pending.
- **FR-006**: The scene field MUST follow the camera in nested ranges with coarser detail farther away,
  and update only the regions affected by movement or edits.
- **FR-007**: Dynamic sky visibility MUST attenuate only sky and environment diffuse light. Direct light,
  emission and surfaces already lit by baked lightmaps or irradiance probes MUST NOT be attenuated again.
- **FR-008**: Objects MUST be able to opt out of occlusion.
- **FR-009**: Per view, the engine MUST report the requested and active method, fallback reason, pending
  and represented mesh counts, dropped objects, memory in use and GPU time.
- **FR-010**: Debug views MUST show the scene distance field and the resulting sky visibility.
- **FR-011**: All memory, object counts, mesh resolution and per-frame update work MUST be bounded.

### Key Entities

- **Lighting method setting**: the project default and the per-camera choice.
- **Mesh distance field**: derived, cacheable data for one geometry.
- **Scene distance field**: per-view nested ranges composed from mesh fields around the camera.
- **Lighting status**: the per-view report of what actually ran.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All acceptance scenarios pass with rendered pixels on every platform claimed as supported.
- **SC-002**: Existing golden scenes are unchanged with the method off.
- **SC-003**: On the reference GPU (NVIDIA RTX 4070, 1920x1080, release build), Milestone 1 adds at most
  2.0 ms of median GPU time in the benchmark scene with a moving camera and moving objects.
- **SC-004**: Milestone 1 uses at most 128 MiB of GPU memory for one view in the benchmark scene.
- **SC-005**: For reference shapes, sampled mesh distance differs from the true distance by at most one
  voxel diagonal.
- **SC-006**: A developer can enable the feature and read its status by following only the user guide.

The target for the complete system is at most 6 ms on the reference GPU at the same resolution. It is a
planning figure for later specifications, not a Milestone 1 gate.

## Decisions for review

Approving this specification accepts the values below. Change any of them before approval.

1. **First platforms**: Vulkan on Windows and Linux, and Metal on macOS. Browser, iOS, visionOS and
   Android use the fallback until separately validated.
2. **Geometry in Milestone 1**: static meshes including authored and combined ones. Terrain, skinned and
   morphed occluders come later.
3. **Budgets**: SC-003, SC-004 and the 6 ms system target on the reference GPU.

## Assumptions

- The renderer's compute passes are the execution base. Compute with storage buffers is already used (GPU
  visibility culling, the path tracing radiance cache), but no engine pass creates, writes and samples a
  volume texture. Planning must prove that first on each platform in decision 1; a failure returns here.
- Metal acceptance needs macOS hardware or CI with a real GPU. Without it, Metal stays unclaimed.
- Applications that do not set a project default keep today's behavior.

## AdaEngine Design

### Current contract

`Environment3D` is attached to every perspective camera and holds screen-space reflections (on by
default), screen-space GI, path tracing (both off), irradiance probes and an optional static
[world distance field](../../Documentation/DistanceFields3D.md). That static field shadows the primary
sun from a pre-baked asset. It does not follow the camera or provide GI, and it stays unchanged. There is
no engine-level project lighting setting.

### Proposed ownership

| Module | Responsibility |
| --- | --- |
| AdaRender | Volume textures, compute bindings, capability reporting |
| AdaAssets | Mesh distance field format, validation and cache |
| AdaScene | Extraction of occluder geometry, transforms and edits |
| AdaCorePipelines | Settings, field composition, sky visibility pass, status and debug views |
| Editor | No new controls in Milestone 1; loading and saving a scene keeps the new value |

The proposed public surface is a `globalIllumination` value on `Environment3D` with the cases
`projectDefault`, `off` and `dynamic`, a render resource for the project default, an occluder opt-out
component and a statistics resource in the style of `Render3DPathTracingStatistics`. The plan may refine
names without changing behavior.

### Alternatives considered

- **Hardware ray tracing first**: shorter route to a first image because Vulkan ray queries exist, but it
  excludes Metal and browsers. Rejected as the base.
- **Extending irradiance probes**: smaller, but gives no reflections and keeps the leaking and placement
  limits of a regular grid.
- **Screen-space only**: already available as SSGI; it cannot see off-screen or hidden geometry.

### Platform constraints

Claim a platform only after its GPU pixels are validated. Headless builds compile the shaders but prove
nothing about rendering.

### Validation

- Swift Testing for settings, serialization of old scenes, field building, cache invalidation, bounds and
  rejection of damaged cache files, and for a Studio scene load and save keeping the method.
- GPU suites nested under `Render3DGPUTests`, run through `script/validate_gpu.sh`, covering the room
  scenarios, camera travel, runtime edits and the off path.
- The release benchmark described in `AGENTS.md` for SC-003, run on a quiet machine.

### User documentation

- Article: `Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md`.
- Navigation: the 3D Topics of `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`.
- Content: what Milestone 1 does and does not do, enabling it, platforms, status and debug views,
  occluder limits such as thin walls, memory and performance.
- Example: a room scene that enables the method and prints its status, built and run before review.
- Checks: DocC generation and the offline documentation check where it applies.

### Studio visuals

None in Milestone 1. Studio controls come with Milestone 5 and need an approved rendered proposal.
