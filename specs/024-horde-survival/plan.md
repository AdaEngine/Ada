# Implementation Plan for Horde Survival

## Summary
Use one native game loop for play and profiling. Drive the swarm through AdaECS and present individual sprites with the engine's existing 2D pipeline.

## Technical Context
Swift 6.2 language mode, standalone SwiftPM executable, local AdaEngine, Windows Swift 6.3.1 and Vulkan. Seeded combat runs in bounded world coordinates. Profile one simulation step per frame and sample monotonic frame intervals after warmup. Keep camera, HUD and cosmetic variation independent of simulation.

## Constitution Check
The user approved the linked [design](spec.md). The package owns all new code, has no Studio UI, and changes no engine contract. Swift Testing, contribution evidence, documentation and an independent reviewer apply.

## Project Structure
Use Benchmarks/HordeSurvival for application startup and settings, encounter state, localized collision checks, ECS and presentation, report collection and tests. Author Benchmarks/HordeSurvival/README.md and link from Benchmarks/README.md. See [decisions](research.md), [state](data-model.md), [interface](contracts/cli.md) and [launch](quickstart.md).

## AdaEngine Validation
Run production-path Swift Testing through the contribution TDD runner. Build release, verify both guide commands, inspect the native scene, count submitted enemy instances, check resize and keys including game over and restart. Compare repeated seeded profiles and changed presentation, test both populations and check invalid options. Record hardware, interval statistics and missing evidence honestly. Verify navigation, contribution review checks, independent Ada review and Done. No shared GPU code or generated docs are planned.

Link the comparison guide Documentation/HordeSurvival.md from Benchmarks/README.md alongside the game's launch guide.
