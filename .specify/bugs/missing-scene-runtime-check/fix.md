# Run the hosted scene binding checks

- **Slug** — missing-scene-runtime-check
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

The quality job now selects a Swift runtime check for changes to Sources/AdaUI/Scene. It reuses the already built tests covering script HUD bindings, hierarchy propagation, skeletal animation and model extraction. Existing recipe priority, runner permissions, dependency, GPU and platform checks are unchanged.

## Validation

Run the workflow recipe selector with a single scene binding edit, and again with all changed paths. Check the actual argument vector for each. The original selector omitted the required runtime command. Both now select the same nonempty Swift test filter. The complete change set also selects the platform and dependency checks.

See [test results](test.md) for reproduction. This optimization does not change authoring, public API, scene formats or configuration.
