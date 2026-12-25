# ADR-0042: Editable outdoor environment presets

Date: 2026-12-23. Status: Proposed. Implementation: Planned. Priority: P2.

## Context

[PostProcessPreset3D](../../Sources/AdaCorePipelines/CorePipelines/PostProcessPreset3D.swift) copies a named
camera look into ordinary editable values. A landscape also needs coherent sun, sky and haze. Applying an outdoor
look must not silently overwrite an artist's grading, lens or project performance settings.

## Decision

Offer explicit value-based outdoor recipes, initially clear noon, low sun and overcast. AdaCorePipelines resolves
a recipe to environment values and a separate optional sun patch. AdaScene applies the sun patch only to an
explicitly selected directional light. The calling tool previews the changed fields. With an absent or ambiguous
sun it offers environment-only application or cancellation. Never create or reorient an arbitrary light.

| Group | Owned fields |
| --- | --- |
| Sky and haze | Atmosphere enablement, intensity and aerial scale, cloud enablement and coverage, height fog enablement, colour, density, base, falloff, start and cap |
| Exposure, opt-in | Manual exposure EV and auto-exposure enablement only. Leave adaptation limits and speeds unchanged |
| Sun, opt-in | Direction, colour and intensity of the nominated light |

Preserve all other fields, including tone mapper, bloom, grading, lens, GI mode, shadow quality, cloud seed, time,
wind, season and platform budgets. Author recipe values against [ADR-0034](0034-outdoor-lighting-calibration.md).
Keep calibration independent of artistic choices. Store resolved values with the scene so later recipe edits cannot
silently change an existing shot. Report inactive effects on degraded tiers without losing the authored values.

## Alternatives and consequences

Live links to a global preset make look development convenient but couple releases to saved content. Bundling
quality switches into the recipe hides cost. Value copies require reapplication for updates and make ownership
and undo explicit. A future Studio control needs its own visual proposal.

## Acceptance

- Apply each recipe twice. The second application produces no change. Diff every field outside the selected groups,
  including custom colour grading and auto-exposure limits. Round-trip a scene after changing the recipe catalogue.
- Test missing and multiple suns, cancellation, a read-only target and one undo for the entire edit. No partial
  changes survive a failed application. Compare three fixed daylight frames at the same camera and quality.
- Document the ownership table and an environment-only example alongside
  [Camera Look](../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/CameraLook.md). Verify existing Neutral and
  Filmic behaviour remains unchanged.

See the [comparison set and capture protocol](../Research/OutdoorRenderingReferences.md) for reference scenes, limits and evidence requirements.
