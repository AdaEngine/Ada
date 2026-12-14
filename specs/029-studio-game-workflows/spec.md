# Game development workflows for the Ada Studio agent

**Work item** `029-studio-game-workflows` · **Kind** Improvement · **Created** 2026-12-14 · **Status** Draft

## Clarifications

### Session 2026-12-14

- Q. Which projects should benefit? A. AdaEngine games written in Swift and AdaScript.
- Q. Who uses the skills? A. Game creators through the agent bundled in Ada Studio. No global installation or contributor skills.

## User Scenarios & Testing

### 1. Try an idea in the current game (P1)

A creator asks for a fishing prototype where a rare fish bites only at dusk. They want to test the timing before investing in more content.

**Independent test.** Ask for a design only, then ask for a playable experiment in an existing AdaScript project.

- The design identifies the decision under test, the smallest playable loop, timing boundaries, feedback, retry and deferred content. A design request leaves the game untouched.
- The build request uses the existing game and fishing guidance. Check a cast before dusk, during dusk and after a restart. Distinguish eligibility from a random successful catch. A missed catch alone proves neither.
- A request to change one timer stays local. A full game request still uses the established whole-game workflow.

### 2. Connect mechanics, levels and story (P1)

A Swift project has a locked ferry. The player can pay a fare or earn passage by helping the ferryman.

**Independent test.** Request the fare rules, the dock layout and the dialogue separately. Then change the fare.

- The system design identifies who owns the fare, wallet and passage state. It covers insufficient funds, exact payment, duplicate interaction and reset.
- The level design gives a reachable route to both solutions and a recovery path if the player leaves mid-task.
- The dialogue specifies the conditions and effects of each choice. Returning after the favor cannot charge another fare. Changing the fare identifies affected prompts and checks without rewriting unrelated content.

### 3. Investigate difficulty and prepare a demo (P1)

A creator says the first upgrade takes too long. They want a balance check, feedback from a playtest and a safe demo scope.

**Independent test.** Give the agent a cost of 60, a starting balance of zero and a reward of 8 per catch, with no other income or expenses. Repeat with the reward unknown.

- The first report shows why seven catches fall short and eight suffice. It makes no claim about minutes without timing data. The second names the missing reward and leaves the catch count unassessed.
- Player notes, measured results and suggestions remain separate. A regression case checks buying at the threshold and retrying after a reset.
- The demo review lists blockers, optional cuts and polish in priority order. A review leaves project files and publication state unchanged.

### Edge cases

Absent design notes do not block a small change. Conflicting code and notes are reported with their sources. If no player participated, the report identifies the missing human assessment. If the host cannot run a test, show the exact remaining check and continue independent analysis. Never turn unavailable evidence into a pass.

## Requirements

### Functional requirements

**FR1.** Make the following eight focused workflows discoverable through the bundled catalog. The upstream column identifies source material for adaptation. The output column defines the minimum useful result for an applicable request.

| Studio skill | Upstream workflows | Result for the creator |
| --- | --- | --- |
| `ada-prototype` | brainstorm, prototype, vertical-slice | A question, playable scope, first minute, success signal, evidence and a recommendation to continue, change direction, stop or gather evidence. Distinguish a quick experiment from a representative slice. |
| `ada-game-systems` | quick-design, map-systems, design-system, propagate-design-change | Rules, inputs, state transitions, values and dependencies. For a small edit give only the change, impact and acceptance checks. |
| `ada-level-design` | team-level | A route from spawn to goal, pacing, teaching beats, landmarks, optional paths, failure recovery and traversal checks. |
| `ada-narrative` | team-narrative, consistency-check | A playable sequence of choices, prerequisites, consequences, continuity and checks for unreachable or repeating branches. |
| `ada-balance` | balance-check | Sourced values, units, assumptions, calculations, progression outliers, a proposed adjustment and a comparable retest. |
| `ada-playtest` | playtest-report, bug-report, bug-triage | A session protocol or analysis of supplied notes. Distinguish observations, reproduction steps, severity, hypotheses and follow-up questions. |
| `ada-game-qa` | qa-plan, smoke-check, regression-suite, test-evidence-review | Critical paths and past defects mapped to steps, expected outcomes, actual evidence, uncovered risks and repeatable checks. |
| `ada-game-polish` | scope-check, cut, team-polish, release-checklist | Compare the brief to the playable build. Protect the core loop, rank cuts and polish by player impact, identify release blockers and name the next verification. |

**FR2.** Route from `ada-game-builder` and `ada-autonomous-studio` by intent. Load only relevant instructions. Preserve genre selection, game UI guidance and the existing design, plan and progress notes. Reuse scene, coding, asset, Tweaks, build and visual verification skills when relevant. No new required project files.

**FR3.** Respect the user's requested scope and the host's permissions. Advice, audits and playtest analysis default to a response in chat. For requested edits preserve the project's language, active target, authored scenes and existing work. No implicit content removal, repository operations, software installation, upload or publishing.

**FR4.** For Swift use available project targets and tests. For AdaScript use supported script tests and runtime inspection. Prefer the selected product entry for end-to-end checks. Record destination, initial state, actions, expected and actual outcomes. Reuse a seed only when the project supports one. Separate calculations, observed gameplay, rendered frames and human feedback.

**FR5.** Keep skill instructions self-contained and available offline in the resource bundle. Preserve attribution to Donchitos, the pinned revision and the full MIT notice. Each adapted skill must carry attribution through browser export.

### Key entities

A workflow is a discoverable set of instructions. A check ties one player action to an expected result and evidence or a gap. A recommendation describes a change the creator can evaluate. These use the existing chat and project notes.

## Success Criteria

- **SC1.** All eight workflows can be found by a relevant topic query and read individually in the shared catalog and browser resource set. The 69 genre sheets remain available. Existing desktop greeting size limits still pass.
- **SC2.** Evaluate all three scenarios, including both language paths, the missing-data case and a host without Play. Record the observed outputs separately from catalog tests. Report any unavailable live sessions.
- **SC3.** A design-only request, a balance audit and a demo review produce zero game edits. The targeted timer change introduces no unrelated game systems or mandatory planning files.
- **SC4.** Each new skill has a documented example request, an observable result and a verified route from the agent guide. No example requires Claude Code.

## Assumptions

The requested adaptation focuses on workflows a game creator can use inside the editor. The existing genre library and whole-game flow already cover initial scaffolding. Studio session tools vary by host. Discovery helps the agent select instructions and cannot guarantee a particular model response.

## AdaEngine Design

### Scope and ownership

Extend the [bundled skill model](../../Documentation/Designs/agent-genre-skills.md) under `Editor/Sources/AdaEditor/Assets/AgentSkills/`. Keep one top-level directory per workflow with a single readable entry, concise name and searchable description. Preserve the existing genre prefix for genre sheets only. Keep the distinctive intent in the first 72 characters of each summary. Reuse the current tool contract, prompt budget and project permissions.

Desktop and mobile share the skill store. The browser exports the same entries and may expose fewer operations. Use each host's actual capabilities. Do not promise native Swift compilation in the browser or a stepped simulation on every host. No editor interface, runtime, network service or tool API changes.

### Source and alternatives

Adapt the [upstream workflows at abc0de79](https://github.com/Donchitos/Claude-Code-Game-Studios/tree/abc0de79d6ceb0b5d7aa693945849b3937afbe6a/.claude/skills) under the [MIT license](https://github.com/Donchitos/Claude-Code-Game-Studios/blob/abc0de79d6ceb0b5d7aa693945849b3937afbe6a/LICENSE). Extend the existing `AgentSkills/NOTICE.md` and identify the upstream workflows in each footer. Keep specialist perspectives as checks within a single session. A direct import would require Claude-specific tools, hooks and team roles. A single handbook would load unrelated instructions for a small request. Exclude sprint administration, engine setup, live operations and automated release actions.

### Documentation and verification

Publish `Editor/Documentation/AgentGameWorkflows.md` for creators and link it from [AgentCatalog.md](../../Editor/Documentation/AgentCatalog.md). Update the [agent tools reference](../../Editor/Documentation/AgentGuides/agent-tools.md). Include the fishing and ferry examples, host limitations and the evidence expected for each request. Verify guide links, skill names, metadata, native and browser discovery, routing, attribution, prompt size and the applicable offline documentation check. Exercise the examples against the workflows and distinguish scenario review from executed game tests.
