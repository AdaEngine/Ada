# Public API of Milestone 3

Additive; a scene saved by Milestone 2 decodes unchanged, and no setting is added to `Environment3D`. The method
stays `.dynamic`; screen probes, their filters, the sun shadow rule and the dimmed reflections are part of it.

- `GlobalIlluminationDebugView3D` gains `.screenProbes`: probe positions marked on the image (regular and extra
  probes in different marker shapes, so that the difference does not rely on colour alone) and filled with the
  light they gathered. A scene written with `.screenProbes` and read by Milestone 2 falls back to `.none`, as for
  any unknown value. `.skyVisibility` and `.indirectLight` keep their meaning and now show the probe result as the
  main pass applies it.
- `Render3DGlobalIlluminationStatistics.Snapshot` gains `regularProbes`, `extraProbeBudget` and
  `probeMemoryBytes` (data-model.md, Statistics). `memoryBytes` includes the probe memory.
- `Render3DGlobalIlluminationStatistics` gains
  `func screenProbeCounters(for view: Entity.ID) async throws -> ScreenProbeCounters?`, which downloads the GPU
  counters of the view's last completed frame on request; nil when the view does not run the method. The render
  loop performs no readback (research.md R11).
- New `public struct ScreenProbeCounters: Sendable, Equatable, Codable` with `validProbes`, `extraProbes`,
  `rejectedHistory` (all `Int`) and `rejectedHistoryShare: Double`.
- Behaviour changes without API: the sun's field shadow applies only where its shadow map cannot answer
  (research.md R9, amending 013 FR-201); the environment's specular reflection is dimmed by the probes' visible sky
  in dynamic mode (R10).
- Editor: the debug view list gains the new case through the existing enum; no new controls. The agent contract
  snapshot (`Editor/WebUI/assets/agent-contract.json`) is regenerated if it lists the debug views or statistics
  fields.
