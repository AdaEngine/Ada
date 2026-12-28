# Browser workload decisions

- Use two ordered SpriteRuns for centered, already visible fireflies. Reuse storage and a procedural halo texture. Full entities would mainly stress per-object preparation instead of the high-throughput path.
- Use Mesh3DInstancesComponent with stable IDs for the moving ring, a real directional shadow and a perspective camera. Verify motion and depth in rendered output.
- WindowGroup defaults to fallback pacing in the browser. Use DefaultAppWindow for the games and preserve explicit caps. See the [earlier findings](spec.md#current-evidence-and-boundaries).
- Count host-completed copies. The export's existing stats count acquisitions and can overstate delivery. Avoid per-frame screenshots during timing.
- The separate game pilot showed repeated creation of default texture views. This is a profiling lead. A new measurement must justify any change in the engine, with no modification to external packages.
