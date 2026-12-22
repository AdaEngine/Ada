# Convergence and verification

## Scope and reproducibility

The accepted spec hash is f35f2faf3d2c421c2833c52a3e8055b09f82639924cba40e295966ab6ad872ae. The six scripted routes below are diagnostic samples. Each uses an explicit recipe rather than asking a provider to select one. The browser test uses Chrome, the local dist/playground-cf8683c9/player WebGPU export (API 4), a synthetic starter, the real example transaction and a local preview bridge. Build orchestration uses a test host, so only the Player load, input, rendered output, logs and sound come from a live runtime. No production service was modified.

Local QA files live in `.build-tools/quest-qa/` and are outside version control. The verified subdirectory contains project ZIPs, recordings with audio and HUD images at 960×540 and 1440×900. Reproduce the user journey with [quickstart](quickstart.md) and [briefs](briefs.json).

| Mode and world | Inputs | Observed in the Player |
| --- | --- | --- |
| collect forest | 5 line ru | All five pickups, beacon, victory and R reset |
| collect ice | 3 line en | Three pickups, launch, victory and reset |
| parkour roofs | 4 line ru +checkpoint | Walked off, reset, four landings and win. A separate earlier recording also showed a fall returning to roof 2. |
| parkour lava | 4 line en | Walked off, reset, four landings and win |
| escape ruins | 4 line en | Capture when idle, retry, escape through gate |
| escape station | 4 line ru +key | Capture, blocked approach without key (locked.png), retry, key and escape |

The ZIP for each trial was reimported before playing. In a separate forest round trip the first item moved 2.7 units to the side. The original spot earned nothing, the new one earned one and revisiting did not add another point (relocate.log). Tests exercise the single Undo transaction, permission rejection, stale edits, abort, silent generation, unsupported IDs and provider routing. They cover one failed repair followed by a blocked edit. A full 40-line log once produced a false negative on the station. The regression test now covers eviction of an old movement marker and rejection of unchanged logs.

## Presentation

- Motion — observed movement, airborne travel, contact, pursuit and restart. Calibrated stride rate against the starter rig and added landing compression. Continuous foot contact and turns across all routes remain unqualified.
- Effects — observed pickup feedback, beacon, launch, fall, and outcomes. Full per-frame timing and repeated-action clearance remain unqualified.
- Sound — the browser activated Web Audio and the sampled output went quiet after Stop. Longer preliminary recordings include three retries and two loop boundaries. They predate the final gameplay fixes. No complete listening review or same-revision proof of one soundtrack on all trials.
- HUD — checked changing values in the Player and localized goal/result labels. Fixed missing preview values on Stop and duplicate outcome panels. Both dimensions were captured for the six samples. Full bilingual trial coverage remains open.

## Validation and release blockers

All 375 WebUI tests passed. The final movement smoke passed for all six consecutive fresh projects (smoke.log), including the repeated station trial (station.log). The WebUI build and localization check passed with the sibling panels. All six extracted projects passed strict adastudio validation. The guide and offline documentation checks passed. The Windows DocC run encountered invalid filenames. Linux DocC 6.3.2 under WSL generated StudioWeb and its AdaEngine topic link using local AdaEngine symbol graphs from the cf8683c9 release build. It emitted 39 warnings, none mentioning StudioWeb. This was a single catalog check.

T004 and T006 remain open. No provider timing is inferred from fixture tests or manual recipe selection. The local dev-cloud prerequisite check reports missing PostgreSQL, Redis, Kafka and Cloud service binaries including Identity. Run SC-001–005 on matching baseline and candidate environments with the same live model, permissions and cache state. Keep the two languages separate, preserve same-revision recordings and check all four presentation dimensions. No pass rate, time-to-play claim or release approval is established.
