# Avoid per-field and per-frame work in animated HUDs and script queries

- **Result**: in-contract

On Windows a running 120-actor scene spends roughly half a frame in an annotated AdaScript system. Each unresolved property invokes general conversion on already typed Gravity values and searches a shared VM registry. Numeric HUD inputs used by built-in frame and offset modifiers cause the whole scene to be re-evaluated. A queued main-actor physics step appears expensive while the UI tree is rebuilt, although the actual native simulation is small.

Use a mounted scene and an observed root to reproduce unnecessary invalidation. Keep the public bindings, actual layout changes, validation, script field diagnostics, permissions, lifetimes and general bridge fallbacks. Compare the same before/after Player workloads without changing the level or simulation settings. This is a fix to existing execution paths, with no change to public semantics.
