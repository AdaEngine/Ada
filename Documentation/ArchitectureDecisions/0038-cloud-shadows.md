# ADR-0038: Cloud shadows on outdoor surfaces

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P1.

## Context

[ADR-0031](0031-procedural-atmosphere-and-clouds.md) establishes sky compositing. Its shipped scope leaves the
ground unshadowed. Independent scrolling noise on terrain can darken a meadow while the visible sky is clear.

## Decision

Extend the existing cloud layer with optional direct-sun attenuation. Preserve the accepted sky-only path when off.
AdaCorePipelines projects a bounded, world-anchored transmittance map along the atmospheric sun direction, using
the same cloud base, thickness, seed, weather, coverage, wind and evaluation time as the sky. Low quality samples
the shared 2D weather approximation. Higher tiers integrate the existing density model along a limited light path.
Reuse the fragment-pass approach and existing cloud resources.

Snap the footprint to world texels. Adjust lookup for receiver height along the light ray and fade to full
transmittance outside the valid footprint. Bound the projection at grazing sun, avoid division by a near-zero
vertical component and bypass the map when the sun is below the horizon. Cache at fixed inputs. Invalidate on
seed, time discontinuity, quality or footprint changes. Separate incompatible camera environments.

Multiply direct solar radiance once, alongside geometric shadow visibility, for terrain, foliage and ordinary lit
meshes. Leave emission, the sky disc, ambient probes, other lights and UI alone. Updating cached bounce,
volumetric shafts and path-traced clouds is outside this decision.

## Alternatives and consequences

Per-fragment cloud marching adds work for every receiver. A shared map introduces projection error for high relief
and requires a bounded update budget. An unsupported target skips the map and reports sky-only rendering.

## Acceptance

- A clear layer or disabled feature preserves the original frame and allocates no shadow target when disabled.
  A fixed seed and explicit time produce a repeatable footprint on two receiver heights.
- Advance a single cloud over a white plane, a canopy and an emissive strip. The lit surfaces agree at a shared
  world point, the strip's emission stays constant and camera translation alone does not move the shadow.
- Test low sun, footprint edges, two cameras and a time seek. Report map bytes and update cost per tier.
  Add a moving-shadow example and the limits of each tier to the atmosphere guide. A standalone cloud volume
  validates shape only, so the receiver test is mandatory.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
