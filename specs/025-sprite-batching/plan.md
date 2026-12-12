# Faster sprite preparation

## Summary
Use the existing instanced draw pass with ordered homogeneous groups of centered, translated quads. Retain the current per-item path for comparisons and general sprites. Avoid whole component copies on the optimized AdaECS traversal. Keep one slot and Sprite per enemy. The renderer owns the final instance layout and upload.

## Technical Context
Swift 6.2 language mode. Windows Vulkan is the reference platform. Preserve serial, non-instanced, headless, WebGPU and Metal behavior. Use structured bounded parallel work on independent data, serial small groups, stable joins and no references escaping ECS traversal.

## Constitution Check
The user approved revision f28c0ae5. No unrelated scene, shader or Studio changes. Preserve ADR-0022. Test the production paths before benchmarking.

## Project Structure
AdaECS Query owns direct component mutation and change tracking. AdaSprite owns the group submission contract and render integration. Benchmarks/HordeSurvival owns extraction, the reference switch and profile settings. See [decisions](research.md), [state](data-model.md), [contract](contracts/runs.md) and [usage](quickstart.md).

## AdaEngine Validation
Run Swift Testing through the contribution TDD runner, ECS, sprite and benchmark tests, native GPU validation, reference comparisons, multiple sample windows, native overview draw captures and contribution checks. Document environment limits and unresolved timing targets. Update Documentation/SpriteInstancing.md and Documentation/HordeSurvival.md, link from Benchmarks/HordeSurvival/README.md and check commands, anchors and links. Complete convergence and independent review.
