# ADR-0034: Calibrated outdoor lighting

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P0.

## Context

A landscape can lose most of its distant contrast before the artist evaluates a single tree. The archived Green Valley
sample used density 0.0017, a 70 m start and a 0.96 opacity cap. For a horizontal ray at the fog base, that gives
79.4% fog at 1 km. A density of 0.00055 gives 40.0% with all other settings fixed. This is a calculation using
[heightFogOpacity](../../Sources/AdaCorePipelines/Assets/Shaders/height_fog_3d.wesl), not a measurement of a rendered pixel.

## Decision

Establish a repeatable, opt-in daylight reference in the sample and validation layer. Keep existing scene defaults.
Use the camera's Environment3D, a single designated directional sun and the existing shadow scheduler.
AdaCorePipelines owns the linear HDR result and display transform under [ADR-0019](0019-environment-lighting-and-postprocessing.md).
Use [ADR-0031](0031-procedural-atmosphere-and-clouds.md) for sky and aerial perspective.

1. Place an 18% linear diffuse patch, a white patch and shadow receivers at known distances. Fix camera, white balance,
   exposure and tone mapper. Disable automatic exposure, bloom and grading during calibration. Record incident light
   direction, radiance and environment scale. Match patch luminance before judging saturation.
2. Record clear air, atmosphere alone, height fog alone and both. Aerial perspective runs before local height fog.
   Treat height fog as additional ground haze. Compare densities 0.0017 and 0.00055 with atmosphere off first.
3. Compare one short shadow cascade with a longer, multi-cascade setup at fixed atlas budget. Record split positions,
   bias and contact loss on thin geometry. Do not select a global cascade count from one sample.

## Alternatives and consequences

Changing defaults would alter existing games. An inverse contrast LUT cannot recover a hidden ridge. Fixed calibration
costs a separate reference capture, but isolates authoring choices from regressions in the renderer. The indoor and
outdoor calibration shots remain independent of [artist presets](0042-outdoor-environment-presets.md).

## Acceptance

- Record linear patch values and final frames for low sun and noon. On the fog-only path, inferred opacity at 500 m
  and 1 km agrees with the analytic result within 0.01 for the horizontal ray. Use geometry pixels and a constant fog
  colour with solar scattering disabled.
- Cross each cascade split on a fixed path and compare shadows with a static camera at either side. Report jumps,
  bias gaps and the cost of each configuration. Missing atmosphere support must be visible in the capture record.
- Existing cameras reproduce their baselines. Document the settings, units and a fog-only example in
  [Atmosphere](../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/Atmosphere.md).

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
