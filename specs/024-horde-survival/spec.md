# Feature Specification: Horde Survival

**Work item** `024-horde-survival`
**Created** 2026-12-12
**Status** Draft for human review

An original top-down 2D survival game doubles as a repeatable, playable AdaEngine workload. A lone beacon keeper cuts paths through a swarm of blood mites on a dark salt flat. Every enemy is alive from the opening frame. Zoom out mid-fight to watch the entire swarm close in.

## Clarifications

### Session 2026-12-12

- Q: Which parts of the engine should the game stress? A: The user chose AdaECS and rendering together, with a full-arena view. Each enemy has its own entity and sprite.

## User Scenarios & Testing

### User Story 1 - Survive the swarm (P1)

A player moves with WASD or the arrow keys. The keeper automatically fires piercing shards toward nearby threats and periodically sends out a rotating spiral. Larger mites telegraph expanding rings of hostile shots with gaps to dodge.

**Independent test.** Launch the default game, move through a gap, watch a wave break, take damage and restart.

1. From the first playable frame, 100,000 enemies pursue the player. A clear starting area gives the player room to move.
2. A hit flashes the target. Kills tear openings in the crowd, spray red particles and leave fading pools of blood. Mass kills and player hits kick the camera briefly. The HUD stays still.
3. Contact and hostile shots remove health with a short recovery window. At zero health, show survival time, kills and a restart prompt. R restarts with the same settings and clears the previous run.

### User Story 2 - Inspect the full load (P1)

A developer presses Tab during combat to switch between the follow camera and an orthographic view of the entire bounded arena.

**Independent test.** Toggle twice during a burst, then resize the window in overview. Verify the same fight continues and the whole arena fits, even during shake.

1. Overview shows all enemy sprites at their actual positions. The player has a distinct marker at this scale. Overlap is allowed. No crowd impostors, density map or sampled subset may replace the sprites.
2. Both views keep all enemies active. A compact overlay distinguishes the live population, enemies in the camera bounds, friendly and hostile shots, active effects, frame rate and frame interval in milliseconds.

### User Story 3 - Repeat a fight (P1)

A developer runs the same scripted movement route twice against the local engine, then repeats with a different camera or with effects disabled.

**Independent test.** Compare summaries from two identical runs and a camera-only change. The gameplay results must match even when timings differ.

1. A fixed seed and input sequence drive the same combat as manual play. In profiling mode the keeper survives lethal damage and continues taking hits. Manual play retains game over.
2. The run warms up for 300 simulation ticks and measures the next 3,600 ticks at a nominal 60 ticks per simulated second. Measure one tick per rendered game frame in this mode. Record actual elapsed time even on slower hardware.
3. Print a machine-readable summary and exit automatically. Include settings, seed, viewport, samples, wall time, median, p95 and p99 frame intervals, minimum live population, peak in-view population, peak shot and effect counts, kills, hits and final gameplay checksum. Exclude loading and warmup. Frame intervals include pacing and do not represent GPU execution time.

### Edge Cases

- A kill counts once even when several shards hit together. Replacements enter at the arena perimeter away from the player by the end of the same tick.
- Bound projectiles, particles and stains by lifetime and capacity. Report overflow counts. Under pressure, retire old cosmetics first. Never silently thin the crowd or disable combat.
- Pause freezes combat and effects. Resuming excludes paused time. An interrupted or invalid profiling run must not report a successful measurement.

## Requirements

### Functional Requirements

- **FR-001** Support 100,000 enemies by default and a 200,000 preset. Each enemy independently updates position, pursues, takes damage, dies and returns to play, including outside the camera.
- **FR-002** Keep the arena populated while allowing local gaps. Spread the swarm around the player to avoid a single overlapping pile. Only nearby targets participate in each local collision check.
- **FR-003** Provide the controls, automatic attacks, hostile patterns, health, survival timer, kill counter and restart described in story 1. P pauses manual play.
- **FR-004** Distinguish the bright keeper, cyan shards and amber ring-shaped hostile shots by silhouette as well as color. Keep blood below gameplay sprites. Cap and decay shake. Allow shake and cosmetic effects to be disabled independently.
- **FR-005** Support both views and live counters from story 2. Label in-view counts as geometric counts. Verify actual sprite submission separately in a native capture.
- **FR-006** Allow launch-time selection of population, seed, starting camera, effects, shake and profiling mode. Reject unsupported values with a useful diagnostic. Keep presentation and randomness for effects independent of combat.
- **FR-007** Provide the automated run and summary from story 3 without external services or manual input.

### Key Entities

A run owns the arena, settings, clock, keeper, enemy population, projectiles and transient effects. Each projectile has an allegiance, trajectory, lifetime and hit behavior. A replacement enemy starts with fresh health and hit state. Only combat state contributes to the gameplay checksum.

## Success Criteria

- **SC-001** Verify 100,000 and 200,000 live enemies at every completed combat tick in their respective runs. Observe movement outside the follow view and kills with replacements.
- **SC-002** In a default overview capture, account for 100,000 enemy sprite instances in the submitted draws, separate from shots and effects. Check the rendered result for coverage across the arena.
- **SC-003** During the default scripted run, at least 2,000 damaging projectiles coexist, including both allegiances. Capture a dodgeable pattern, a bloody mass kill, shake recovery and a stationary HUD. Exercise damage, defeat and restart in manual play.
- **SC-004** Two identical profiles on the same build and machine and a repeat with only presentation changed agree on hits, kills and gameplay checksum. Each complete run reports 3,600 measured samples. Record hardware, build, resolution and pacing with the results. No target FPS is assumed.

## Assumptions

Windows desktop is the first validation platform. The initial scope is one offline arena, keyboard controls and original 2D art. Progression between runs, multiplayer, 3D, mobile and browser delivery are outside this version. The 200,000 preset, controls, shot target and automated run length are proposed defaults.

## AdaEngine Design

**Ownership.** A standalone application under `Benchmarks/HordeSurvival/` uses the local engine checkout, following the standalone benchmark precedent in `Benchmarks/SplitEditor/`. The game owns simulation rules, presentation and measurements. Existing AdaECS, AdaSprite and native SAGA rendering contracts remain unchanged. No Studio UI, public engine API or new benchmark dependency is required.

**Alternatives.** Existing isolated CPU benchmarks remain useful for individual operations. This workload runs gameplay and sprite rendering together. A single crowd texture would bypass the requested per-enemy work. Comparing follow and overview with identical combat exercises different rendering loads while keeping the simulated population fixed.

**User documentation.** Publish the developer guide in `Benchmarks/HordeSurvival/README.md` and link it from `Benchmarks/README.md`. Cover prerequisites, controls, both presets, metric definitions, pacing caveats and comparison procedure. Verify the navigation link, run both documented examples from the engine root and check the summary and rendered evidence against SC-001 through SC-004.

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival --profile --seed 42 --enemies 100000 --camera overview
```
