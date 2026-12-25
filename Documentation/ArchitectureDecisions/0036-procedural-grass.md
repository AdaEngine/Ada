# ADR-0036: Procedural grass from terrain placements

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P0.

## Context

A textured clump is cheap in the distance. At eye level it reveals flat intersections and repeating silhouettes.
A separate entity per blade would also make streaming, saves and editor selection scale with blade count.

## Decision

Use the population model from [terrain composition](../Designs/terrain-mesh-composition.md) as the source of
authored patches, exclusion masks and stable IDs. AdaGeometry and AdaScene retain CPU ownership of placement,
edits and streaming. AdaRender holds reusable tuft meshes and instance data. AdaCorePipelines expands and bends
blades in the vertex stage. Rendering a blade creates no collision body, persistent placement or scene entity.

Derive blade identity from the terrain seed, stable patch ID and blade ordinal. Evaluate roots against the same
surface and exclusions as the patch. Generate a nested subset by stable rank when density drops. Use conservative
bounds including maximum bend. Draw segmented near blades, simpler middle tufts and a distant ground-cover response.
The 0–33, 24–98 and 84–235 m bands in the reference implementation are experiment inputs. Choose production
thresholds by projected size and budget under [ADR-0039](0039-vegetation-lod.md).

Stream bounded patch buffers around each view. Share immutable data across views and release it on eviction.
Use indexed instancing without requiring compute or indirect draws. At capacity, reduce distant detail first.
Platforms without the expansion path retain authored clumps. Traced views keep an explicit static fallback.

## Alternatives and consequences

Compute-only generation complicates portable rendering and authoring. Vertex expansion spends additional vertices
and can increase masked overdraw. Measure visible coverage and frame cost alongside submitted blade counts.

## Acceptance

- Replay a patch across region boundaries, two cameras, unload/reload and decreasing density. Surviving roots and
  orientations are identical, pinned exclusions remain clear, and no new blade appears when reducing density.
- Test slope, trail edge, maximum wind and zero density. Compare depth, colour and shadow silhouettes. Verify a
  memory plateau on a repeated route and record visible patches, submitted triangles, draws and resident bytes.
- Compare Zephyr and the meadow reference at eye height. Document patch authoring, density limits, exclusion painting
  and fallback appearance in the terrain guide.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
