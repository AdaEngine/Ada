# Build the Shader Graph baker in its owning package

- **Slug** — shader-graph-baker-package
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Build AdaShaderGraphBaker through the existing AdaEngine dependency and pass its executable path to the integration test. The validation package stages only the two helper sources for direct tests. Its twelve Swift test sources, the AOT fixture and the real CLI scenarios are retained. The renderer’s package-level access stays intact.

## Validation

The staging regression failed because a copy of the complete command-line program lived in a foreign Swift package. Direct compilation of the old source set under that identity also reproduced the package-level protection errors. The isolated support module and both test files now type-check against the engine.

See [test results](test.md) for reproduction. This validation change does not change authoring, public API, scene formats or configuration.
