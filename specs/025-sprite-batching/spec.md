# Faster sprite preparation for Horde Survival

**Work item** 025-sprite-batching · Improvement · 2026-12-12 · Draft for approval

## Goal

Make the same [Horde Survival fight](../024-horde-survival/spec.md) run faster. Target 60 FPS with 100,000 enemies in both camera modes on the Windows reference machine. The stretch goal is 144 FPS. Preserve the 200,000 preset for stress testing.

## Clarifications

### Session 2026-12-12

The user selected direct instance writes, removal of intermediate dictionaries and component copies, batched ECS extraction and parallel preparation. The existing game must keep exercising both AdaECS and rendering. The earlier profile had no frame rate target.

## User Scenarios & Testing

### US1 — Play the same fight faster (P1)

Start a seeded fight, move, toggle the camera, pause and restart. Every enemy remains active. Blood, shake, shots, hit flashes and HUD remain visible in their existing layers. Verify the starting area, a dense late fight, and the full arena at both populations.

### US2 — Compare the two paths (P1)

Run the same route with optimized and reference preparation in separate runs. Compare frame times, live counts, submitted instances and the final combat result. The reference must remain available for diagnosing changes. A run that loses enemies, effects or samples is invalid.

### US3 — Keep existing scenes correct (P1)

Draw overlapping translucent sprites, text, tilemaps and mixed materials. Verify identical ordering, clipping, tint, atlas coordinates and batch boundaries across serial and parallel preparation. Test empty frames, changing visibility, resizing, multiple cameras and transitions between small and large crowds.

## Requirements

- **FR-001** Preserve one entity and sprite per enemy. Update all enemies, including offscreen enemies. No subsampling, reduced simulation rate, replacement crowd images or automatic quality changes.
- **FR-002** Prepare compatible groups once per frame. Avoid per-enemy dictionary insertion, independent sort items and redundant component copies. Write visible instances directly into reusable contiguous instance storage.
- **FR-003** Extract in batches and prepare large groups in parallel. Keep output stable across worker counts. Retain a serial path for small batches and platforms without workers.
- **FR-004** Preserve existing rendering modes, game controls, measurement definitions and defaults. Use optimized preparation by default for eligible groups. Provide a launch-time reference switch for the game without changing other scenes.
- **FR-005** Report the mode used. Compare the same seed, frame windows, effects, resolution, camera and pacing. Distinguish frame intervals from GPU execution time.

## Success Criteria

- **SC-001** At seed 42, match the reference checksum, kills, hits, projectile counts and effect counts. Verify 100,000 and 200,000 enemy instances in submitted overview draws and check that all measured overview frames retain the full count.
- **SC-002** Compare reference and optimized images and ordered draw ranges for representative mixed scenes. Verify no stale frames, lost items, duplicate draws, race failures or growth in retained capacity at a fixed peak workload.
- **SC-003** Run isolated Release comparisons on the Ryzen 9 7900X and RTX 4070 at 1280 × 720 with Vulkan. Repeat each case, recording median, p95, p99 and average FPS. Measure both camera modes, including early and crowded follow windows. Report 60 FPS and 144 FPS attainment separately for each case against 16.67 ms and 6.94 ms budgets. Record the remaining bottleneck and shortfall for any missed target. Require a reproducible speedup in the dense and overview cases without a regression outside measurement noise in the early fight.

## AdaEngine design

**Ownership.** AdaSprite owns a reusable, opt-in submission path for ordered groups of simple quads. Horde Survival supplies flat scene data and retains its game logic. AdaECS owns batched access, scheduling and change tracking. Preserve declared reads and writes. Limit changes in AdaRender to necessary shared integration. No Studio UI, shader format, or backend redesign.

**Rendering.** Follow ADR-0022 and the existing [instancing contract](../../Documentation/SpriteInstancing.md). Give each compatible contiguous group a unique render identity and ordered range. Split at texture, sampler, material, visibility or painter boundaries. Keep ordinary extraction, other contributors and expanded geometry working. Use the existing 96-byte instance layout and rotating GPU buffers. Direct writes target instance storage with a bulk upload on devices that require one.

**Concurrency.** Workers consume stable value batches and produce disjoint ranges in source order. Bound parallelism and join before upload. No ECS pointer escapes traversal, no worker mutates a shared render resource, and no buffer in flight is overwritten. Verify serial equivalence and avoid per-frame task creation proportional to the number of enemies.

**Alternatives.** A lighter ECS query alone improved the earlier overview from 3.13 to 3.45 FPS in a short diagnostic run. The existing instanced renderer already submits the crowd in two draws. The larger opportunity lies in preparing those draws. Globally regrouping by texture would break transparency ordering.

**Compatibility and evidence.** Windows Vulkan is the primary performance target. Preserve Metal, WebGPU, headless and non-instanced fallbacks. Use production Swift Testing coverage, the repository GPU validation suite, native captures and an independent review. Identify unavailable platform checks explicitly.

**User documentation.** Update `Documentation/SpriteInstancing.md` and `Documentation/HordeSurvival.md` with eligibility, ordering, fallback, comparison settings and measured limitations. Link from `Benchmarks/HordeSurvival/README.md`. Check links and run the documented reference and optimized examples using the same arguments below, with the reference switch added for the baseline.

```powershell
swift run --package-path Benchmarks/HordeSurvival -c release HordeSurvival --profile --seed 42 --enemies 100000 --camera overview
```
