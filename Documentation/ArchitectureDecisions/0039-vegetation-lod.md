# ADR-0039: Vegetation LOD and distant canopies

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P1.

## Context

[MeshLOD3DComponent](../../Sources/AdaScene/3D/Components/MeshLOD3DComponent.swift) already selects detail by
projected diameter with hysteresis. Per-tree simplification alone leaves one distant draw candidate per tree.
A tile proxy can reduce that count, but can double the apparent canopy during streaming.

## Decision

Keep individual-tree LOD and [ADR-0020](0020-gpu-visibility-and-animation-lod.md) visibility. Add an optional
group representation derived from stable terrain placements. AdaScene owns membership and revision keys.
AdaAssets stores regenerable proxy data keyed by placement, species, material and generator revision.
AdaCorePipelines selects a resident representation per view and pass. CPU selection remains the reference.

Use a projected-size band with separate enter and exit thresholds. Preserve conservative bounds and crown coverage,
mean colour and height distribution in the group. Start with compact crown meshes. Voxel-derived meshes or
impostors may replace them only after a measured improvement. No native mesh-shader prerequisite.

Keep the outgoing representation until its replacement is complete. During a transition use complementary coverage
from a stable spatial mask in each pass. Outside it exactly one representation owns each covered patch.
Maintain independent shadow-caster selection for off-camera casters. Preserve the separate path-tracing range
and original traced geometry. Use one population for [GI](0037-canopy-light-transport.md) throughout.

## Alternatives and consequences

A fixed distance ignores zoom and viewport size. A permanent second canopy hides streaming gaps but overdraws
the forest. Group proxies add bake cost and overlap memory. If unavailable, keep ordinary instance LOD and report
the fallback. Never discard an artist's pinned edits when rebuilding.

## Acceptance

- Fly the same path both ways with two fields of view. Pause inside the hysteresis band. Verify no switching at a
  fixed size, no empty coverage during delayed loads and no duplicated ownership after a transition.
- Compare near-only and grouped renders at the crossover using silhouette coverage, mean linear luminance and
  temporal difference. Record peak overlap memory, draw candidates and shadow cost before choosing thresholds.
- Test one tree removal, a camera cut and two simultaneous views. Verify the untouched tile is reused. Document
  group regeneration, ordinary mesh fallback and the traced-view boundary in the terrain guide.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
