# ADR-0041: Shared wind and seasonal response

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P2.

## Context

Independent material clocks make gusts jump between grass, crowns and cloud shadows. They also produce unreliable
motion vectors during a camera cut or sequence seek. Clouds already support explicit time in
[VolumetricClouds3D](../../Sources/AdaCorePipelines/CorePipelines/VolumetricClouds3D.swift).

## Decision

Let AdaScene resolve one immutable weather snapshot per world simulation tick. Carry a seed, explicit time in
seconds, horizontal world direction, speed in metres per second, gust scale and normalized seasonal phase.
AdaCorePipelines receives current and previous snapshots. Multiple views of the same world share the simulation
sample. Per-camera quality may simplify the response but must not advance the clock.

Evaluate wind from stable world-space roots and species stiffness. Keep roots anchored, vary tip displacement
smoothly and include maximum displacement in culling bounds. Use the same deformation for depth, colour and shadow
passes. Compute velocity from both poses under [ADR-0017](0017-temporal-antialiasing-and-metalfx.md).
On discontinuous seeks or missing history, reset the previous pose to the current one and invalidate affected history.

Species profiles interpolate colour, retained leaf fraction and mean canopy coverage across a cyclic year.
Use stable instance ranks for leaf loss. Update [canopy extinction](0037-canopy-light-transport.md) when coverage
changes, independently of high-frequency flutter. Evergreens may keep full coverage. Weather linkage is opt-in.
Cloud-layer velocity retains its own scale and override, and explicit local time takes precedence over inherited time.
No calendar, particle simulation, snow accumulation or gameplay physics is implied.

## Alternatives and consequences

CPU mutation of every transform inflates traffic. Free-running shader clocks are cheaper but cannot replay a shot.
Snapshots add binding and history costs. Low tiers may retain a static pose and seasonal tint. Unsupported traced
motion uses a frozen pose with accumulation reset on pose changes.

## Acceptance

- Seek twice to the same tick after different frame rates, pause and swap cameras. Root positions, leaf membership
  and sampled gust phase agree. Zero wind leaves geometry static. Season 1 wraps continuously to 0.
- Compare a gust crossing neighbouring grass and crowns, shadow alignment and motion vectors on the same frame.
  Test a cut, stale history, reverse seek, an evergreen and an explicit cloud override.
- Record update counts and maximum bounds. Document precedence and a reproducible paused-time example in the
  3D environment guide, including what happens on unsupported paths.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
