# ADR-0035: Two-sided foliage lighting

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P0.

## Context

A thin leaf can appear luminous when viewed against the sun. The standard direct-light model in
[flat3d.wesl](../../Sources/AdaCorePipelines/Assets/Shaders/flat3d.wesl) clips negative normal-light cosines.
Turning off culling alone cannot represent light transmitted through the leaf. An emissive texture glows even at night.

## Decision

Add an explicit thin-foliage response to [PBRMaterial](../../Sources/AdaRender/Materials/PBRMaterial.swift).
AdaRender owns the optional parameters and serialization. AdaCorePipelines evaluates them for lit raster surfaces.
Existing opaque, masked and double-sided materials retain their response unless explicitly opted in. A glTF
double-sided flag or a material name never opts an asset in.

Use the existing base colour, tangent frame, roughness, normal texture, alpha threshold and face orientation.
For each light, divide a bounded diffuse budget between a softened front lobe and a tinted back lobe. Weight the
back lobe by the opposite light cosine and authored transmission. Optional thickness attenuates transmission,
with a constant fallback. Apply light visibility to both lobes, keep the specular lobe separate and keep local
occlusion on indirect light. Zero transmission and zero wrap recover the standard response. A crown normal used
for diffuse shaping must not flip the geometric face test.

Use the same masked silhouette and deformation for colour, depth, velocity and directional shadows. Alpha-to-coverage
is a possible multisample optimization only. Single-sample masking is the baseline. For an unsupported shading path,
retain the material data, report the standard masked fallback and label the capture. A path-traced thin-material
model requires separate validation.

## Alternatives and consequences

A bespoke shader per tree prevents material reuse. A full volume subsurface model adds thickness and integration cost
for a single sheet. The bounded approximation loses spatial scattering but works on cards and modelled leaves.

## Acceptance

- Rotate a masked leaf through front, grazing and back light. The transmitted term vanishes with zero light, full
  shadow or zero transmission. A white diffuse test under uniform illumination must not gain energy from the split.
- Check mirrored instances, back faces, normal maps, a moving leaf and alpha holes against the depth and shadow
  masks. Compare a standard double-sided control before and after the change.
- Round-trip parameters and document a backlit leaf, the thickness convention and fallbacks in the 3D material guide.
  Use AlphaBlendModeTest for import coverage and a separate leaf for lighting.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
