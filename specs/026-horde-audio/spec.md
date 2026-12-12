# Horde Survival — healing, spacing and music

**Work item** 026-horde-audio · Improvement · 2026-12-12 · Proposed

## User Scenarios & Testing

### US1 — Recover health (P1)

Defeated enemies can leave a glowing green pickup with a bright plus sign. Guide a wounded keeper near it to recover one of eight health points. Verify that the health display changes and the pickup disappears exactly once. A healthy keeper can leave it for later.

### US2 — Read the approaching swarm (P1)

Start or restart with more open ground around the keeper. Most enemies circle farther out during play. A smaller attacking group can still close the gap. Verify that movement through the crowd, contact damage and projectile patterns remain meaningful in both camera modes.

### US3 — Hear the fight (P1)

Play with an original looping electronic score, bass, drums and a melodic synth line. Hear distinct sounds for firing, enemy defeats, damage, healing and game over. Verify music continuity across camera switches and correct pause, restart and mute behavior.

### Edge Cases

Pause freezes pickup lifetime and playback. Defeat prevents further healing. Restart clears drops and old sounds and restarts the music once. Missing audio service leaves the game playable. Simultaneous kills must not create one sound per enemy.

## Requirements

- **FR-001** Roll once per kill at the death point, before enemy replacement. Use a separate seeded drop stream. Pickups last 15 simulated seconds and heal automatically within 32 world units, capped at eight health. Leave unneeded pickups on the ground until expiry. Limit active drops to 128, replacing the oldest at capacity.
- **FR-002** Increase the initial clear radius from 110 to 180 world units. Add 60 units to the normal orbit distances. Retain one quarter of the previous fast attackers as direct pursuers, with the others circling at 60 units. Keep all enemies active. No invisible force field or change to damage distances.
- **FR-003** Enable music and sound by default for interactive play. M toggles all game audio without changing system volume. Keep the setting across restart. Limit overlapping sounds, combine repeated events and give healing and incoming damage priority.
- **FR-004** Keep scripted profiling silent, including music preparation. Preserve the two population presets, live enemy counts, reference renderer, camera modes, existing effects and measurement window. Healing and spacing apply equally during profiling. Include pickup state in deterministic gameplay comparisons.

## Success Criteria

- **SC-001** Verify drop and no-drop outcomes, collection at the radius boundary, full health, expiry, defeat, pause, restart and bounded storage. Observe a pickup and healing in a running game.
- **SC-002** Check minimum opening distance and pursuit behavior at both populations. Verify that a circling enemy inside its target radius backs away and direct pursuers can still inflict damage.
- **SC-003** Check audible music across a loop, distinct combat and healing sounds, mute, pause, resume, defeat and restart on Windows. Verify bounded playback during kill bursts and silent play with no audio service.
- **SC-004** Compare seeded 100,000-enemy profiles with different presentation settings on the same build. Require matching combat and pickup results, 3,600 samples and all enemies submitted in overview. Also run 200,000 overview. Report timing against the 60 and 144 FPS budgets. Changed movement makes earlier checksums obsolete.

## Assumptions

Start with a 0.5% drop chance per enemy, about one in 200 kills. A previous 100,000-enemy scripted fight produced over 20,000 kills in 65 simulated seconds. The pickup encourages moving toward a reward. Permanent immunity or automatic healing on every kill would remove that choice.

## AdaEngine Design

Extend [Horde Survival](../024-horde-survival/spec.md) while preserving the [sprite batching contract](../025-sprite-batching/spec.md). Only the benchmark owns the game rules, pickup visuals, audio composition and playback. Use existing AdaAudio and synthesis support with a single music loop and a bounded pool of reusable sound effects prepared at startup. No external recordings, new engine APIs or Studio changes. Target native Windows Vulkan and preserve existing package portability.

Update [the game guide](../../Documentation/HordeSurvival.md) and [benchmark entry point](../../Benchmarks/HordeSurvival/README.md) with controls, drop rules, sound, silent profiling and comparison limits. Check links and exercise both examples from the repository root.

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival --profile --seed 42 --enemies 100000 --camera overview
```
