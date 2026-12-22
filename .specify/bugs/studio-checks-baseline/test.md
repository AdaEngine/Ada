# Tests — Studio runtime and AdaScript draft checks

- **Result**: verified

The existing macOS Swift Testing run reproduced two AdaScript draft source
failures and two in-process Play failures after the workspace had ample disk
space. The failing code and fixtures were unchanged from main. A targeted
rebuild and rerun passed all eight tests across the runtime, draft tools and
agent chat UI suites, without changing their assertions.

The native agent contract was regenerated with the rebuilt Studio. The
exported API content was equivalent to the previous snapshot after
normalizing key order and generated scene identifiers, and the renderer
source fingerprints are current.
