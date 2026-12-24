# ADR-0040: Terrain variation across ground cover scales

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P1.

## Context

[TerrainTextureVariation](../../Sources/AdaAssets/Terrain/TerrainTextureVariation.swift) already defines seeded
orientation, offsets, cell scale and macro tint. [Terrain composition](../Designs/terrain-mesh-composition.md)
requires consistent transforms across associated maps. Grass can still disappear into a uniform green surface if
the terrain shader and the population sampler disagree about where grass grows.

## Decision

Extend the existing terrain-local variation contract with a shared cover estimate. AdaGeometry derives it from
layer weights, authored population density, slope restrictions and exclusions. AdaAssets stores only reproducible
inputs and optional versioned derived tiles. AdaScene invalidates affected tiles plus the sampling border on edits.
Do not infer grass density from the current frame's visible instances.

Use continuous terrain-local coordinates across region boundaries, including negative coordinates. Sample all
associated material maps with the existing seeded transform and correct tangent-space normal orientation after
flips and rotations. Preserve painted layer IDs and weights. Fade unresolved microdetail using the pixel footprint.
Use filtered coverage and the species' mean colour and roughness to approach the distant appearance as blade
coverage decreases under [ADR-0039](0039-vegetation-lod.md). Apply macro tint once, in linear space.

Exclusions such as paths suppress grass contribution at every distance. The approximation adds no new geometric
surface, opacity, collision or GI occluder. Missing cover data falls back to the existing terrain material.
Old assets with the option disabled retain their original texture and seed interpretation.

## Alternatives and consequences

Increasing texture resolution alone repeats the same landmarks. A second independent noise texture can move a
grass patch off its painted mask. Sharing coverage costs filtered tile storage but also gives a diagnosable field
for transitions. No new terrain document format is required for a cache.

## Acceptance

- Render a painted diagonal path across two regions and a negative-coordinate boundary. Compare coverage on
  shared samples at every supported LOD. The path stays clear after save, reload, brush undo and tile eviction.
- Rotate and mirror a known normal-map pattern under a fixed light. Verify albedo and normal features remain
  aligned. Changing density must leave the canonical paint and pinned placements unchanged.
- Compare near, transition and far frames with variation off, macro tint alone and shared coverage. Record
  seam profiles, mean patch luminance and additional texture reads and bytes. Document a path-edge example
  and how to disable the approximation in the terrain guide.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
