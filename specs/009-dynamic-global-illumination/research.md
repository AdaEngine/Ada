# Research and decisions

Facts below come from the checked-out sources and the pinned SAGA checkout on 2026-12-05.

## R1. Volume textures

- **Fact**: `SAGATypes.TextureDescriptor` has `depth`, and the Vulkan and Metal backends handle `.d3`.
  AdaRender's `TextureDescriptor` has no depth, so a `.texture3D` it creates is one slice deep.
- **Decision**: add `depth` (default 1) to AdaRender and pass it to SAGA. The scene field uses `r32f`
  volumes written by compute.
- **Rationale**: smallest change that matches the approved ownership. `r32f` already exists.
- **Alternatives**: a 2D slice atlas (as the static field does) or a storage buffer. Both avoid the
  change but need manual addressing everywhere and block hardware filtering.
- **Unverified**: compute writes to a volume through AdaRender, shader reflection of
  `texture_storage_3d`, and filtering of `r32f`. Phase 1 proves them.
- **Revised after measurement**: the trace samples the volumes with a repeating linear sampler. Eight
  manual fetches per step cost about 2.4 ms in the benchmark, over the 2.0 ms budget (SC-003). Instead of
  a second shader with manual fetches, a device without `supportsFloat32TextureFiltering` keeps ordinary
  lighting and reports that reason. Desktop Vulkan and Metal GPUs provide the feature.

## R2. Mesh field data

- **Decision**: signed distances stored as 16-bit normalized values, uploaded into one storage buffer.
  The composition pass reads it. No 3D upload path is needed.
- **Rationale**: 2 bytes per voxel keeps 64 maximum-size fields inside 32 MiB.
- **Alternatives**: one 3D texture per mesh (binding limits); 32-bit values (twice the memory).

## R3. Scene field

- **Decision**: four camera-centred levels of 128x128x128 voxels with voxel sizes 0.1, 0.2, 0.4 and
  0.8 m, toroidal addressing, 8-voxel bricks, and at most 512 brick updates per frame. The CPU assigns
  instances to dirty bricks.
- **Cost**: 32 MiB per view for the volumes. Level 0 covers 12.8 m and level 3 covers 102.4 m.
- **Thin walls**: a surface thinner than the voxel is thickened to one voxel at that level.

## R4. Where sky visibility applies

- **Fact**: the main pass writes ambient diffuse, ambient specular and baked light into one indirect
  target, so a later composite cannot separate sky diffuse.
- **Decision**: draw a depth prepass, trace visibility at half resolution with temporal history, and
  sample the result in the main pass through a shader variant. Multiply only the environment irradiance
  term and the flat ambient fill. Lightmap and probe contributions keep their value.
- **Rationale**: satisfies FR-007 exactly, and the off path compiles the existing shader unchanged.
- **Starting constants**: 4 cones, 32 steps, 20 m range, history that settles within 30 frames.
- **Current constants** (internal): 4 cosine-weighted rays per half-resolution pixel with cone radius 0.05
  of the distance, 64 directions spread over 4x4 pixel blocks and turned every frame, 48 steps, 20 m range,
  history weight 0.15 and a 4x4 filter that stays on one surface. Cones at fixed elevations were replaced
  because they missed openings, so surfaces that saw a skylight stayed black.
- **Alternatives**: tracing per fragment (overdraw cost); a composite-time multiply (also darkens
  specular and baked light).
- **Limit**: blended surfaces are not in the prepass, so they keep unattenuated sky light, as the spec
  Edge Cases require for Milestone 1. The article must say so.

## R5. Which geometry occludes

- **Decision**: take base meshes and instance placements from `ExtractedMesh3DSources.meshes` before
  visibility culling. Skip skinned, morphed, terrain and blended parts, and entities with the opt-out.
  Alpha-tested parts count as solid. `castShadows` does not control occlusion.

## R6. Building and caching

- **Decision**: build in at most two background tasks from positions and indices. Closest-point queries
  use a small position-only BVH. The sign comes from ray parity on three axes; a mesh with boundary
  edges gets a two-sided field thickened by half a voxel.
- **Resolution**: voxel size from the mesh extent, 4 to 64 voxels per axis.
- **Cache key**: 128-bit digest of positions, indices, resolution policy and builder version. Files go
  under the project cache directory when one is provided; otherwise results stay in memory.
- **Alternatives**: reuse `PathTracing3DBVH` (its triangles carry shading data and it is internal to
  another module).

## R7. Settings surface

- **Decision**: debug views are a separate Environment3D property.
- **Rationale**: `DebugView3D.allCases` fills the Studio inspector list, so new cases would change
  Studio UI, which the approved specification excludes.
