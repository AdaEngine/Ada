# ADR-0037: Canopy light transport in dynamic GI

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P1.

## Context

The [dynamic GI guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/DynamicGlobalIllumination.md)
documents that masked geometry blocks sky as a solid surface in the distance-field representation. A rectangular
leaf card can therefore block light through its cutouts. Opting out the whole tree removes useful canopy shade.

## Decision

Introduce an opt-in, coarse extinction field for marked crowns in SOLYARA. Keep trunks and opaque branches in
the mesh distance field. Replace only the selected leaf parts in the opaque occluder list. Do not remove the whole
tree because one part uses masked foliage. Terrain can receive shade without becoming a distance-field occluder.

AdaScene supplies stable canopy bounds, coverage, height profile and mean diffuse colour per authored population.
AdaCorePipelines accumulates nonnegative extinction per metre into bounded cells aligned to the active GI ranges.
Integrate optical depth along sky and diffuse probe rays. Transmittance is exp(−sum(extinction × path length)).
Use the original population once per cell, independent of how many visual LODs are resident. Blend estimates
across range boundaries rather than multiplying overlapping representations.

Respect the independent occlusion and light-contribution flags in
[GlobalIlluminationOccluder3D](../../Sources/AdaCorePipelines/CorePipelines/GlobalIllumination/GlobalIllumination3D.swift).
Feed eligible canopy diffuse energy through the existing surface-lighting budget once. Do not add a second ambient
term or attenuate direct shadow maps twice. Rebuild dirty cells after edits, streaming and seasonal changes. Until
valid data is available, retain the previous valid representation or fall back to the existing mesh path atomically.

## Alternatives and consequences

A second full voxel GI solver duplicates scene management. Per-texel leaf intersections cost more and still need a
distant model. Coarse density trades leaf-scale detail for stable shade and adds memory and invalidation work.
The proposal affects dynamic GI only. Other GI modes and path tracing retain their current lighting.

## Acceptance

- Compare open sky, solid roof, sparse and dense crowns. Empty cells transmit one, increasing density never brightens
  the sky term and subdividing a homogeneous cell preserves optical depth within floating-point tolerance.
- Exercise all four occlusion/contribution combinations, mixed trunk and leaf submeshes, LOD overlap, moving the
  camera across cell boundaries and deleting a tree. No persistent dark footprint may survive invalidation.
- Record field memory and update work. Show sky visibility separately from bounce in the GI guide and label the
  fallback on targets where dynamic GI is unavailable. The SSGI reference illustrates colour bleed only.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
