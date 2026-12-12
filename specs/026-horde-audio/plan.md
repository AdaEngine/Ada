# Healing and sound
## Summary
Apply approved dba99ebc to Horde Survival. Keep all work in the benchmark and its guides.
## Technical Context
Swift 6.2 language mode. Windows Vulkan with Swift 6.3.1. Use existing AdaAudio on the main actor and deterministic Encounter state on the fixed tick. No engine changes.
## Constitution Check
Approval recorded. Use Swift Testing against the real encounter, real synth and native Release app. Preserve ECS and renderer counts.
## Project Structure
HordeKit owns pickups, enemy movement, procedural audio and presentation. See [state](data-model.md), [decisions](research.md) and [input](contracts/play.md).
## AdaEngine Validation
Run behavioral Red, Green and Refactor, Release tests and native gameplay with audio, seeded profiles and camera checks. Update Documentation/HordeSurvival.md and navigation in Benchmarks/HordeSurvival/README.md. Check links and commands in [usage](quickstart.md). Run contribution checks and independent review.
Link the profile guide from Documentation/SpriteInstancing.md alongside the existing benchmark link.
