# Checking collection and restart on fixed routes

## English control — launch the rocket

The same archived `3 line en` game ran in both hosts. Its rule is that two batteries leave the rocket grounded and the third launches it. We checked the rocket's actual vertical position alongside the counter and the outcome. Both hosts passed. This is a prebuilt control and contributes zero trials to the English generation comparison.

| Observation | Playground in Chrome | Ada Studio on Windows |
| --- | --- | --- |
| Two batteries | Tick 111, 2/3, unfinished, rocket height 0 | At 2 s, 2/3, unfinished, rocket height 0 |
| Third battery | Tick 225, Victory, height 2.312 | Victory at 2.5 s, then height 20 at release |
| R restarts | Tick 265, 0/3, unfinished, height 0 | At 12.5 s, 0/3, unfinished, height 0 |
| Collect again | Tick 330, 1/3 | At 16.3 s, 1/3 |
| Evidence | All 12 assertions passed. The two frames show the grounded and airborne rocket. | Live world snapshots, ordered pickup events and no script errors. Camera frames show victory and reset. |

The browser held W on ticks 1–94, 121–180 and 270–324, with R on ticks 235–236. The desktop run held W from 0.25 to 10.25 s, tapped R at 11.4 s and held W again from 13 to 16.05 s. The two hosts sampled different moments of the launch. Compare each trajectory against the rule, without comparing absolute heights between hosts.

## Earlier control — collect the fireflies

On 27 December 2026 the same saved forest game let the player win in **both Playground and Windows Studio by holding W**. This was the expected result. The test author chose a straight route with all five pickups on the player's initial line of travel. At four pickups the game was still running. The fifth ended the round. Both victory frames show a beam above the beacon. R restored the start. The [proposed evaluation](spec.md) uses this result only as a control for the test setup.

The [original diagnostic report](../046-playground-one-shot-3d/convergence.md) identifies the forest sample as an explicitly selected `5 line ru` recipe. No model chose the route, no new game was generated and no human rated enjoyment. The test verifies the saved game's behavior on two runtimes. It provides no evidence about Ada AI's design choices or how enjoyable a fresh game is. This historical Russian sample is outside the English-only generation comparison.

### Forest results

| Observation | Playground in Chrome | Ada Studio on Windows |
| --- | --- | --- |
| Input | W down at tick 1, up at 270. R down at 298, up at 300. | W down at 0.25 s, up at 12.1 s. Tap R at 12.8 s. |
| First pickup | Tick 55 showed 1 of 5 | The first nonzero sample showed 1 of 5 |
| Before the last pickup | Tick 195 showed 4 of 5 and unfinished | The 6 s snapshot showed 4 of 5 and unfinished |
| Finish | Tick 280 showed victory | The 7.5 s snapshot showed victory |
| Restart | Tick 320 showed 0 of 5 and unfinished | The final snapshot showed 0 of 5, unfinished and the player back at the origin |
| Evidence | 8 of 8 assertions passed, two camera frames and ordered events | Live component values, two camera frames, ordered events in the editor output and no scenario errors |

Both runs used the 960 × 540 game surface. The two victory frames also reveal a presentation difference. The browser sky is dark purple with stars and the native sky is light blue. The captures do not establish the cause. The Windows runner uses elapsed time. The snapshot just after R still showed victory on one run. Wait for the next observed state within the deadline before judging reset. Do not compare the two clock readings as generation times.

### Reproduce the forest checks

1. Open a copy of the archived forest project (`quest3d/collect/forest/5/line/ru` in the original sample). The files in this archive predate the current generator. For another project, verify the names and positions first. Place no new objects and make no code edits.
2. In fresh solo Play, avoid turning the camera. Hold W until a result or the end of the observation window. Watch the actual player and pickups. Check that the beacon stays off at four, then look for the fifth pickup, victory and the lit beacon. Release W, press R and observe the score, player and pickups again.
3. For an automated replay, use [the browser scenario format](../../Editor/WebUI/src/play-scenario.js) or [the desktop tool](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileAgentTools.md#desktop-game-verification) with the inputs above. Read `Objective` → `quest.display` → `progress`, `finished` and `goal`. In the native scenario also watch the player's transform. A completed command with no relevant observations is inconclusive.
4. Save the game frames, state changes and input sequence against the same project revision. A pass on this control requires the straight route to work. Test route choice separately on a fresh game whose English prompt requires it.

## Other checks on this workstation

| Check | Result and boundary |
| --- | --- |
| [Browser integration test](../../Editor/WebUI/test/play-scenario-browser.mjs) | Passed with a simulated provider and real WebGPU Player. Score went 0 → 1 → 1 → 0. The injected double award produced 0 → 2 → 2 → 0 and failed. Restoration passed. Three jumps matched at tick 42. Mouse and simulated touch exercised Start and Restart. All 13 example tests passed. |
| Windows CLI 1.0.0 | Strict validation passed on copies of all six archived 3D samples. The native Side Runner example also passed validation. Its separate test command exited 3 during loading. The runner could not resolve `Transform` or `AudioSource` in `Tests/RoundTests.ada`. No gameplay assertion was reached there. The [engine test](../../Tests/AdaEngineTests/PlaygroundSideScrollerTest.swift) explicitly registers both components. The cause in the installed CLI needs separate investigation. |
| WebUI on `ab04a35c2` | 452 passed, 64 failed. The native contract freshness check failed. The first mismatch was `EditorComponentRegistry.swift`. The quest test module failed to load, so some checks were never discovered. This prevents a clean comparison on this revision. |
| Clean control on `29a83cfb9` | The contract check and all 527 WebUI tests passed. This is a diagnostic control only. Keep the two checkouts separate and rebuild the native contract from matching sources before comparing generator changes. |

Commands used from the repository root, with the installed Windows CLI, a prepared Player export, Playwright and local sample directories available.

```powershell
python Editor/scripts/export-web-agent-contract.py --check
pnpm --dir Editor/WebUI test
node Editor/WebUI/test/play-scenario-browser.mjs
adastudio validate --project .build-tools/quality/forest --lint strict --format json
adastudio test --project .build-tools/quality/runner --format json
```

The browser integration test needs `ADAENGINE_WASM_TEST_DIST` pointing to an export containing `studio/` and `player/`, `SAGA_CHROMIUM` pointing to Chrome and `SAGA_PLAYWRIGHT` pointing to the Playwright module. This run used Chrome 159.0.8154.113 and playwright-core 1.66.0 on Windows. The existing `072-final-web` export and installed Studio are separate runtime builds. Neither has been established as a build of the new worktree.

## Local evidence

The worktree keeps the reports and input sequences under `.build-tools/quality/`. The English rocket control uses `web-ice-input.json`, `web-ice.json`, `web-ice-0.jpg`, `web-ice-1.jpg`, `ice-input.json`, `ice-scenario.json` and `ice-editor.log`. All 14 files in the native project matched their ZIP entries after the run.

The forest trials use `web-input.json`, `web-forest.json`, `web-0.jpg`, `web-1.jpg`, `zip-input.json`, `zip-scenario.json` and `zip-editor.log`. The native report lists its camera frame paths. Two earlier Windows probes used a separate extracted fixture. The short hold reached four pickups and the longer hold won. Both are excluded from the matched archive comparison. The reported browser and desktop results for the forest used the same forest ZIP.

| Local artifact | SHA-256 |
| --- | --- |
| Original `quest-qa/verified/ice.zip` | `22c6a1e8aa27f3d4a39f88fbccd77891441b2246d2e814846b5f7f1001e9eb91` |
| Original `quest-qa/verified/forest.zip` | `88a0277e9bb53df1ad0e6545b32e90861a44cf754481121233ace0e6450e500c` |
| `AdaWebPlayer.wasm` | `6ae2afb12af991c282de0c78d4aad90d8d791c64371e75b0571fb104d6fe40fa` |
| `AdaEditor.exe` | `e4bfc4bdc6e0aced19bff3895f0f29e940754569384ac98a143d50ab0d6896da` |
