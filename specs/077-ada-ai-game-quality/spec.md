# Ada AI game quality in Playground and desktop Studio

**Work item** `077-ada-ai-game-quality` · **Created** 2026-12-27 · **Status** Draft for review

A creator should receive a game in which the requested actions matter, the controls respond and the player can finish and try again. Compare fresh games from English prompts separately in Playground and desktop Studio. The [local pilot](pilot.md) replays a deliberately straight route to check the test setup. Only fresh generations enter the comparison. Human playtests assess enjoyment separately.

## Clarifications

### Session 2026-12-27

- Where should quality be evaluated? In both Playground and desktop Studio, with separate results.
- What matters most? Mechanics, controls and an engaging gameplay loop.
- Which prompts should we send? English only, on both hosts and for both versions.
- How should we treat the archived forest game? Its straight route was selected for repeatable checks. Winning with W is expected and carries no quality penalty.

## User Scenarios & Testing

### User Story 1 — Play a complete round from one request (P1)

A creator asks for a game about collecting five fireflies to light a beacon. A tester starts a fresh game without correcting the assistant or editing the project.

1. With no input, the game cannot award progress. Pressing, releasing and reversing movement affect the player as advertised. Returning to a collected firefly awards nothing. Four distinct pickups leave the beacon dark and the fifth lights it exactly once.
2. The player sees the outcome. Restart restores the starting position, items and score. A pickup works again in round two. A second restart does not duplicate objects or handlers.
3. For a chase, waiting can lead to capture. A locked exit refuses a player without the key. A player with the key can escape. For parkour, walking off an edge before and after the checkpoint returns the player to the correct place. Landing on the final platform wins.

### User Story 2 — Give the player a reason to act (P1)

A creator wants a small game that rewards a decision or a well-timed action. Play the same level twice from a clean start.

1. When a brief requires a route choice, test both a straight run and a route that changes direction. Verify that a player cannot skip the requested choice. The intended route must remain discoverable and reachable. A blocked or impossibly difficult route fails.
2. In parkour, contrast a mistimed jump with a successful one. In pursuit, compare waiting with an escape attempt. Record what the player saw, what they did differently and what changed.
3. A creator may explicitly request one-button play, a straight tutorial or a relaxing walk. Preserve that intent. Judge timing or exploration only when the game calls for it. Never add an unwanted enemy, timer or loss condition to inflate difficulty.

### User Story 3 — Compare changes fairly (P2)

A maintainer compares the current and proposed generators. Each report shows which games improved, which broke, which were unverified and what players preferred. A replay of an old game can diagnose a runtime difference. Only independent fresh generations measure how each host creates games.

### Edge Cases

Keep failed builds, timeouts, missing capabilities and denied permissions visible. An empty test selection, an old frame, a missing observation or an agent's own success message cannot establish a pass. If a valid game uses different names or controls, record a matching input trace or a manual playthrough. Lack of automation alone leaves the result unverified. If a project changes mid-test, discard the stale verdict and identify both revisions.

## Requirements

### Functional Requirements

- **FR-001** Improve game construction and self-checks in both hosts. Before finishing, the assistant should exercise a requested mechanic and verify its effect when the host permits it. Preserve existing approval, correction and time limits. Repeat a failed check after a repair. Report what worked, what failed and what was left unchecked in the creator's language.
- **FR-002** Provide repeatable evaluation with separate results for prebuilt controls, fresh Ada AI generations and human play. Offline checks must work without model charges. Only explicitly authorized live runs may consume credits, within a stated cap. Use disposable projects, keep evidence local and exclude account data, keys and private conversations.
- **FR-003** Freeze a comparison set before tuning. Use only the English field of each of the [six 3D briefs](../046-playground-one-shot-3d/briefs.json). Add two independently written English challenges outside the six presets. One tests 2D movement and collision with a recoverable mistake. The other requires a 3D route choice and a return trip. Keep exact new prompts, checks and solutions outside production guidance. Send only the English prompt, without any other fields or translations. Keep normal language support unchanged. No special cases keyed to benchmark wording.
- **FR-004** For every attempt, test the intended path and a plausible wrong path. Check input response, real progress, outcome, applicable failure or recovery, restart and round two. Verify consequences against visible gameplay and available live state. Compare idle and single-direction play with the intended route when relevant. A mechanics pass requires the requested actions, correct state changes on both paths and a playable second round, with no user correction. Count a shortcut only when the player bypasses a required action or decision identified from the brief before the run. Fail the affected rule. Holding a key while legitimately collecting every required item is valid. Keep preselected test routes out of the shortcut count.
- **FR-005** Compare matching versions within each platform. Keep model, provider, starting project type, permissions, hardware, runtime conditions and budgets fixed. Alternate version order, identify cold starts and preserve the first result and all repairs. Report first playable time, final reply time, tool rounds and credits when available. Skip speed comparisons for unmatched builds. Never replace a failed attempt with a successful rerun.
- **FR-006** For one pair chosen in advance per core family on each platform, give a player the same goal and controls in both versions, hide the version labels and alternate order. Observe the first attempt without coaching. Record help needed, retries, the choice or skill that changed the outcome and which version the player would play again, including ties and neither. Record participant count. Without human sessions, leave enjoyment unassessed.
- **FR-007** Keep a case-level report with evidence for each verdict. Separately report mechanics, avoidable shortcuts, human preference, presentation and cost. The [existing browser acceptance criteria](../046-playground-one-shot-3d/spec.md) remain unchanged. This English-only comparison does not certify bilingual coverage, visual or audio quality, or full browser acceptance.

### Key Entities

A **brief** pairs a creator request with private expected behavior. A **trial** identifies the host, build, model, language, attempt, project revision, actions and observations. A **pair** compares the same case under comparable conditions. A **playtest** records a person's observed actions and preference separately from automated trials.

## Success Criteria

### Measurable Outcomes

- **SC-001** On each host, the straight collection control must pass without a shortcut flag. Separate checks must detect a double award, premature victory, broken restart and a bypass of a required action, such as walking across a gap that requires a jump. Restoring each broken rule makes its check pass. Missing evidence and a stale revision never pass.
- **SC-002** Each version receives six core and two unfamiliar English prompts on each host. The full comparison covers 8 prompts × 2 versions × 2 hosts = 32 initial generations. Count interrupted trials in the denominator. Report unstarted trials as missing and leave the comparison incomplete. Show raw changes by case and the two results for each core family. The proposed mechanics targets per host are at least 5/6 core cases and 2/2 unfamiliar cases. With only two unfamiliar cases, both must pass to reach the original 75% target.
- **SC-003** Claim a measured improvement for a host only if more cases pass with no increase in unintended shortcuts, or fewer unintended shortcuts remain with no drop in passes. Neither set may lose passing cases in aggregate. Report individual regressions. Confirm changed outcomes with two additional paired attempts before calling a change repeatable, requiring the same direction in at least two of three pairs. Preserve the original totals. A small sample supports claims about those cases only.
- **SC-004** Report player preference separately for all three pairs per host. A positive result in this sample requires a preference for the candidate in at least two pairs, with a concrete reason connected to controls, decisions or retry. Report negative or inconclusive results as observed. Do not infer general enjoyment from these sessions.

## Assumptions

The first comparison targets desktop Chrome and Windows Studio with keyboard and mouse. The creator prioritizes mechanics and controls. Presentation remains part of existing acceptance. Start with two cases per host and version, the firefly game and the unfamiliar 2D game. This costs up to eight initial generations and can expose a broken setup before a full run. Reuse these results only if all comparison conditions stay fixed. Human participation, a live service budget and additional runs are separate from approval of this document. No production deployment, model training, new Cloud service, mobile work or editor UI changes are proposed.

## AdaEngine Design

Playground owns its [creation guidance and automatic check](../../Editor/WebUI/src/quest.js) and [level layouts](../../Editor/WebUI/src/quest-scene.js). Desktop Studio owns its bundled game-building guidance and [Play scenarios](../../Editor/Sources/AdaEditor/Agent/EditorPlayScenario.swift). Match the route to the actions in the request. Preserve explicit layouts, diagnostic samples and ordinary authoring. Use each host's existing tools and limits. Browser checks may use fixed ticks. Desktop checks use elapsed time and bounded observation windows. An independent evaluator checks the saved game outside the assistant's turn. The pilot shows how to verify progress, completion and restart after a movement check. The evaluator must never supply a recipe or a solution during a fresh generation.

Keep evaluation in contributor tooling and test targets. Align the [browser autonomy guide](../../Editor/Documentation/AgentAutonomy.md) and [desktop guidance](../../Editor/Documentation/AgentGuides/agent-tools.md) with verified capabilities. Expand [Ada AI in Studio](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioCloudAI.md) and [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) for creators. Explain a firefly request, controls, a failed and successful route, restart and verification limits. Run the example in both hosts. Check [DocC Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md), [offline navigation](../../Documentation/DocCTheme/guides.json), generated guide freshness, links and documentation builds before independent review.
