# Bug Assessment: macOS Mesh Terrain tests time out intermittently

- **Slug**: macos-mesh-terrain-suite-flakes
- **Assessed**: 2026-12-28
- **Verdict**: confirmed intermittent failure
- **Severity**: high
- **Result**: in-contract

## Evidence

[macOS CI 52110059706](https://github.com/AdaEngine/Ada/actions/runs/52110059706)
passed 3,843 tests in the default configuration, then failed two of 48 Mesh
Terrain authoring tests in readiness polling loops.
[Run 52033972986](https://github.com/AdaEngine/Ada/actions/runs/52033972986) failed
the same fixed-step readiness assertion.
[Run 52018039844](https://github.com/AdaEngine/Ada/actions/runs/52018039844) failed
the preview and population readiness assertions.

## Reproduction and remediation

The failing command uses `ADAENGINE_HEADLESS=1 swift test --traits MeshTerrainAuthoring --parallel --filter "MeshTerrain|TriangleBoolean|TriangleIndexEdges"`.
The affected tests are in separate suites and each suite only serializes its own
members. They use the process-wide `RenderEngine.shared` and await asynchronous
preparation with eight-second deadlines. The logs show missed readiness deadlines.
The exact source of the delay on macOS remains unconfirmed.

Use the serial runner already used for the macOS default suite and the explicitly
enabled Mesh Terrain suites on Ubuntu and Windows. Keep the trait, headless
setting, filter, assertions, and per-test deadlines. Exercise the serial sequence
on Linux and verify the change on a macOS runner when available.
