# Verification of Playground agent context and gameplay

- **Slug**: playground-agent-context
- **Tested**: 2026-12-26
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

## Summary

The browser reproductions from the assessment pass on the corrected code. Player checks confirmed controls, objectives and restart after reopening three disposable projects. These checks cover the browser and the generated gameplay scripts. Hosted model quality and billing were outside this local trial.

## Checks performed

| Check | Command or action | Result | Observation |
| --- | --- | --- | --- |
| Context overflow | Run the grouped browser loop against the same large read twice in one batch, with workflows loaded | Pass | The largest body fell from 207,972 to 124,993 bytes. The full request and both call IDs reached the next round within the 190,000-byte limit. |
| Long conversation | Request 45 file reads and a final answer | Pass | All 46 candidate requests retained the brief and latest results. No extra generation or fixed round limit was introduced. |
| Images and diagnostics | Switch to a text-only provider and change projects or generations | Pass | Stale images and validation stayed out of new requests. Prior messages remained saved. |
| Tool recovery | Exercise Plan, Build, cancelled preflight, a failed check, a repaired check and invalid grouped arguments | Pass | No unauthorized write or duplicate commit. Missing, stale or failed evidence never verified movement. All 147 binding names round-tripped through the native encoding. |
| Scene reads | Add 320 entities to a 2D project and read the scene four times, seven samples in Node 24.15 | Pass | Median 258 ms before. The first group with the fix took 2.34 ms. Cached groups took under 0.02 ms. |
| Real window | Render production React with a visible response and 30 hierarchy rows in Chrome at 1440 × 900. Flush a reply update and measure the tree 11 times per run. | Pass | With a stubbed viewport, median update time went from 99.5 to 0.9 ms. Reverse-order control runs measured 97.9 and 0.8 ms. |
| Web regression | `cd Editor/WebUI` and `pnpm test` | Pass, exit 0 | 527 passed, zero skipped, cancelled or failed after review corrections. |
| Build and static checks | `pnpm run build`, `pnpm run check:localization` and Prettier on the scoped JavaScript | Pass, exit 0 | Production bundle built. All matched files passed formatting and 1,191 messages passed the localization check. |
| Documentation | `python Editor/scripts/update-offline-documentation.py --check` and `python scripts/check-docc-guides.py` | Pass, exit 0 | 72 offline guides, 92 classifications, 85 topics and 29 Studio IDs. |
| WebGPU and AdaScript | `node Editor/WebUI/test/play-scenario-browser.mjs` with local Chrome, Playwright and a built Player API 4 | Pass, exit 0 | Ordinary scoring, an intentional failure, its repair, repeatable jumps, frame capture, mouse, touch, 13 rule tests, failing and empty filters and the progress binding. |
| Export | Export project ZIP, add readable titles and a short controls file, verify scene entities and all original resources, import into a clean browser and press actual keys | Pass | All three games won and restarted. No saved chat, page exceptions or runtime diagnostics. |

## Output excerpts

Each behavior slice ran through the repository TDD runner. Initial failures included the over-budget payload, truncated tool pairs, pre-ready Player dispatch, a stale build result, Stop during preflight, missing control evidence and per-tick HUD invalidation. The latter changed width twelve times in twelve small steps. It now changes twice, catches up within one stationary tick, and reflects a finish and reset immediately.

- The Player score sequence was `0 → 1 → 1 → 0` with best score 1. The injected fault produced `0 → 2 → 2 → 0`. The repaired run reproduced the initial sequence.
- The forest logged `quest:collect 1`, `quest:collect 2`, `quest:collect 3`, `quest:win` and `quest:restart`.
- The station logged `quest:loss`, `quest:restart`, `quest:move`, `quest:win` and `quest:restart`. The median sampled Player frame rate during the same keyboard route rose from 14 to 41 FPS. With the new editor and original unmodified game it was 11 FPS. A stationary progress binding in a diagnostic copy isolated the cost. The shipped bar remains live.
- The authored 2D test project passed eight assertions on initial state, left and right movement, the finish and reset. The final ZIP also produced `flag:win` and `flag:restart` under keyboard input.

### Input token estimates

Replay the same calls on `ebb6bc12b` and the candidate. Include the provider system instruction, schemas, conversation and generation prompt in each round with the [Qwen3-Coder-Next tokenizer and template](https://huggingface.co/Qwen/Qwen3-Coder-Next/tree/a7fbcb5c0e12d62a448eaa0e260346bf5dcc0feb). These are estimates for synthetic conversations. The baseline includes requests that a real server could have rejected.

| Scenario | Requests | Before | After | Fewer input tokens |
| --- | ---: | ---: | ---: | ---: |
| New forest, grouped contract 8 | 3 | 33,321 | 29,821 | 10.5% |
| New station, grouped contract 8 | 3 | 33,114 | 29,607 | 10.6% |
| New 2D example lookup only, contract 8 | 2 | 31,360 | 18,672 | 40.5% |
| Existing project and controls, contract 2 | 7 | 129,751 | 83,366 | 35.7% |
| Repeated large read, contract 2 | 3 | 131,388 | 78,583 | 40.2% |
| Continuation, contract 2 | 8 | 381,732 | 164,940 | 56.8% |
| Repeated long session, contract 2 | 46 | 3,649,294 | 1,970,128 | 46.0% |

### Independent review regressions on 2026-12-26

- The first review found lost earlier instructions when selected code was present, missing active visual references after a tool call and plans that could finish after a rejected check. The new tests reproduced all three issues before the corrections.
- `node --test test/agent-context.test.mjs test/annotations.test.mjs test/agent.test.mjs` ran in WebUI. Four cases initially failed. All 43 passed after correction at this stage. The cases include Russian instructions, a selection of 8,000 characters, 57 older reads, a legacy message, multiple rounds of annotation data, and an image budget conflict.
- `node --test test/agent-context.test.mjs test/agent-work.test.mjs test/agent.test.mjs test/ada-ai-tools.test.mjs` ran in WebUI. Three cases initially failed. All 47 passed after correction. The approval checks cover a malformed filter, unavailable test action, invalid Play input, successful correction, and an unrelated successful test after a genuine failure.
- A separate seeded Node probe generated 160 text-only contract 8 histories with Unicode, escaped paths, duplicate and mixed reads, stale runtime feedback and previous creator images. It checked the current request, earlier instructions and every call pair in the final payload. The 379 selected tool groups contained 1,477 complete pairs. Peak encoded size including model, schemas and messages was 169,410 bytes before the provider envelope.
- Replayed both sets of token measurements after the corrections. The table shows the final run. Session and project identifiers can cause small differences between runs.
- Follow-up tests with the same plan suite reproduced two failures when the order of object fields changed. A retry of Space remained blocked, and a repeated patch produced `jump!!` instead of `jump!`. A separate failure reproduced correcting the generation on an identical edit. All 52 cases in the extended suite passed. The project recorded one Undo entry. A different key or file did not clear the original failure.
- The secret scan flagged a dummy credential literal in the new vision fixture. The test now simulates the local Codex transport and uses no key. The scanner passed without an exclusion.

## Residual risks

- A local Gemma 4 E4B model chose and applied both 3D projects via the grouped browser tools. In an early forest reply it misidentified Shift. The controls receipt now names sprint explicitly. The station reply correctly distinguished confirmed movement from the remaining checks. Final ZIP builds replayed the recorded tool calls on the updated code.
- A free-form 2D attempt on that small model exhausted its 24-request fixture allowance before producing the requested finish and restart. The 2D gameplay check used an independently authored fixture through the real tools. The allowance was confined to the fixture. The browser has no new request ceiling.
- Live paid generation, production deployment and invoiced usage were skipped. The measurements describe a local Windows workstation using headless Chrome 159 and a prebuilt WebGPU Player. Browser focus without user activation emitted a policy warning. Clicking the game enabled real keyboard input. Other devices, graphics drivers, network conditions and provider behavior can differ.
- The original module-type warning for the export plugin's editor math remains in the Node build log. Editor layout, GPU rendering, provider schemas and Cloud code are unchanged.

## Recommendation

The reproduced browser issues are ready for independent review. Track model-specific game completion and interruption rates separately in normal hosted evaluations.
