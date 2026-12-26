# Playground agent context, verification and responsiveness

- **Slug**: playground-agent-context
- **Fixed**: 2026-12-26
- **Assessment**: ./assessment.md
- **Status**: applied
- **Result**: applied

## Summary

The browser now preserves the creator's current brief and complete recent tool exchanges within the hosted request budget. The game loop checks the current Player revision and reports what it observed. Streaming replies reuse unchanged scene data, and the escape game's progress bar no longer forces a full overlay update for each small movement.

## Changes

Paths below are relative to `Editor/WebUI/` unless stated otherwise.

| File | Change | Behavior |
| --- | --- | --- |
| `src/agent-context.js` | Added | Account for UTF-8, JSON escaping, schemas and instructions. Prefer the latest call group, creator decisions and actionable summaries. Keep the saved conversation separate. |
| `src/agent-guidance.js` | Added | Load selected workflows and describe available operations and the current contract policy. The complete workflow catalog remains searchable. |
| `src/agent.js` | Modified | Own the run before awaiting capabilities, use the Player's current catalog, pass cancellation to edits, preserve tool pairs, avoid duplicate viewport refreshes and track failed checks for approved plans. |
| `src/agent-work.js` | Modified | Treat unsuccessful verification as an error. Hide internal runtime feedback from creator messages. |
| `src/ada-ai-tools.js`, `src/scene-tools.js` | Modified | Return focused repair hints derived from advertised schemas or the failing scene operation. Reject invalid arguments before dispatch. |
| `src/creation.js`, `src/quest.js`, `src/store-replies.js` | Modified | Match the starter and creator's language, use valid example identifiers, distinguish movement from startup and explain remaining checks. Preserve the existing one-repair allowance. |
| `src/input-actions.js` | Modified | Describe existing bindings in the named format accepted by grouped configuration. Withhold an incomplete list if imported controls cannot be represented. |
| `src/agent-tools.js`, `src/authoring.js` | Modified | Recheck cancellation at asynchronous edit boundaries. |
| `src/preview.js`, `src/studio.js` | Modified | Wait for the correct Player instance. Reset validation ownership on install, share immutable scene reads by document generation and omit history from viewport copies. |
| `src/documents.js`, `src/platform.js`, `src/scene-codec.js` | Modified | Cache exact serialized byte counts for long strings. Decode binary data in a typed array. Accept a complete last stream event without a trailing newline. Parse canonical JSON quickly while preserving the lossless YAML and integer path. |
| `assets/quest/Feedback.ada` | Modified | Keep the exact progress in the simulation. Batch small visible width changes and settle on pause, finish and restart. |
| `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md` and `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json` from the repository root | Updated guide and regenerated offline entry | Explain a playable 2D brief, verification, Stop, recovery and large result excerpts. The existing StudioWeb navigation entry is unchanged. |

## Tests added or updated

- `test/agent-context.test.mjs` covers hosted payloads, current instructions, prior decisions, grouped recovery and real tool dispatch.
- `test/agent-startup.test.mjs` covers cold startup, cancellation, project ownership, replay and stream termination.
- `test/agent-window.test.mjs`, `test/scene-codec.test.mjs` and `test/agent.test.mjs` cover window reads, chat limits, lossless scenes and browser execution.
- `test/ada-ai-tools.test.mjs` and `test/quest.test.mjs` check strict arguments, reported controls, missing input evidence, genuine errors and repair boundaries.
- `test/play-scenario-browser.mjs` drives the real game HUD script at fixed ticks and observes its published width independently of processor speed.

## Local verification

Focused tests ran through the repository's Red, Green and Refactor commands. All 527 tests in `pnpm test` passed after the review corrections. The production build, localization and offline guide checks ran locally. Browser trials used loopback servers, disposable projects, Chrome and the existing WebGPU Player. See [the test report](./test.md) for measurements and limits.

## Deviations from assessment

- Cold-start testing reproduced a tool dispatch before the WASM bridge was ready. The fix therefore includes preview ownership and the cancellation path through authoring and scene edits.
- Offline model trials exposed malformed nested calls, misleading control names and repeated edits. The fix also covers the grouped argument diagnostics, the mismatch between stored and accepted input formats, starter guidance and Store examples.
- A keyboard replay of the exported station showed a second performance issue in the generated game. The progress binding invalidated the overlay every frame. Holding that binding constant in a disposable copy isolated the cost. The fix and the browser regression include the existing game script. The editor layout, scene art and renderer are unchanged.
- The discoverable guide and its offline copy document what a creator can verify and how to continue safely.

## Independent review corrections on 2026-12-26

- `src/agent-context.js` reserves space for previous creator instructions, including older conversations without display labels. Long automatic selections can be removed from a previous request while preserving the original in the project.
- Vision providers receive the current submitted reference during tool rounds. When two complete image sets exceed the shared image budget, the most recent capture takes priority for that round. The reference returns on the next round. Earlier turns and text-only models receive no images from this process.
- `src/ada-ai-tools.js` and `src/agent.js` identify rejected verification attempts even when schema or capability checks stop them before dispatch. A corrected retry can clear that rejection. Tests that ran and failed still require a matching successful check.
- Follow-up checks reproduced a repeated patch and a blocked retry caused by JSON property order. `src/agent-work.js` and `src/agent.js` now compare approved operations by their values, preserving array order and recognizing previous receipts. Updating the generation precondition alone preserves the identity of the requested edit. The live revision must still match.
- `test/agent-context.test.mjs` covers the three independent review findings, actual retry outcomes and saved message integrity.

## Follow-ups

Measure real completion rates and invoiced usage under the service owner's normal evaluation process. The local fixtures exercise browser behavior without purchased generations. Open-ended 2D logic still depends on the selected model.
