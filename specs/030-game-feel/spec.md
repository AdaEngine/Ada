# Game feel and player experience in Ada Studio

**Work item** `030-game-feel` · **Kind** Improvement · **Created** 2026-12-14 · **Status** Draft

## Clarifications

### Session 2026-12-14

- The creator asked to integrate the key ideas from kociden/sakurai-skill into the existing workflows or add skills where useful.
- The target remains the built-in Ada Studio agent for Swift and AdaScript games. The creator left the split between skills to the implementer.

## User Scenarios & Testing

### 1. Find the cause of a sluggish jump (P1)

An AdaScript creator asks for a review of a jump that feels late. The jump must still reach the same platforms.

**Independent test.** Provide a trace with input accepted at 0 ms, upward motion at 16 ms and a visible pose change at 96 ms. Repeat with only a screenshot.

- The agent identifies the 80 ms gap between motion and the visible pose. It distinguishes a possible animation issue from measured input latency and suggests a discriminating comparison with the same jump path.
- With a single image it states what can be seen, leaves timing unknown and requests or describes a timed run. A review leaves the scene untouched.

### 2. Make an action readable without changing the rules (P1)

A Swift creator wants a stronger landing, with no camera shake. A second creator wants satisfying placement in a quiet puzzle.

**Independent test.** Ask for one experiment per game, then ask how to check both with sound off.

- Inspect the event and its timing before recommending effects. Identify the first visible response, strongest cue and return to control. Protect the landing surface, input, collision and scoring.
- The puzzle gets feedback suited to placement and the next decision. Neither example requires a pause, flash, camera kick or louder audio. Verify readability at play scale with sound muted.

### 3. Understand why players abandon a challenge (P1)

A creator reports five seconds of forced waiting after each failed attempt. New players miss a safe route. Experienced players always take the safe route because the harder one pays the same.

**Independent test.** Ask for a review with no telemetry, then supply observations from one new player.

- The agent separates learning the mechanic, the risk of each route, the value of the reward and the wait before another meaningful action. It preserves intentional tension and proposes one measurable change at a time.
- The response explains how to teach through play and check a retry. It keeps the individual observation separate from claims about the player population.

### Edge cases

Intentional wind-up, suspense, dialogue and tactical commitment can be part of the design. Compare against the creator's intent. Distinguish render frames, simulation steps and wall time. Without a known rate, preserve frame counts. A project may lack Play, sound monitoring or timing traces. State the missing evidence and continue the analysis that is possible.

## Requirements

### Functional requirements

- **FR1.** Add a single on-demand skill, `ada-game-feel`, for responsiveness, weak impact, jump control, camera follow and recovery. Both game builders must point to it for matching requests. A whole-game build considers the first meaningful decision and how the player recognizes success in its existing milestones.
- **FR2.** Diagnose a specific interaction from input through rule change, visible or audible response and recovery. Identify the uncertain interval, propose one reversible change and specify what must remain constant. Compare equivalent runs on the same destination. Distinguish measurements, hypotheses and player reports.
- **FR3.** Integrate player-facing decisions into existing skills where they arise. Prototype and system design identify the interesting choice, payoff and intended audience. Balance compares viable strategies, fairness, chance and the cost of failure. Level design introduces a mechanic through a safe action and checks transfer under pressure. Playtest, QA and polish distinguish meaningful play from forced waits and check repeat attempts.
- **FR4.** Coordinate poses, silhouettes, foreground contrast, camera framing, HUD hierarchy and sound priority at the event that matters. Check the first response, anticipation, contact and recovery in context. Keep decorative motion independent of gameplay collision. Respect reduced motion, avoid forced flashes and preserve meaningful cues without sound or color alone. Offer hit stop only as a context-dependent experiment with explicit timing and state checks.
- **FR5.** Follow the existing project's language, host tools, permissions and verification rules. Reviews stay in chat unless edits are requested. For authorized changes, use the existing source of truth for tuning and the narrowest applicable tests. Preserve unrelated work, declared constraints and genre identity. No new required notes, project settings or runtime features.

## Success Criteria

- **SC1.** Topic searches for game feel and responsiveness find the new entry. Native and browser resources expose the same instructions. The desktop greeting stays within its current limit, all eight prior workflows remain searchable and all 69 genre sheets remain available.
- **SC2.** Evaluate all three scenarios, including the missing-evidence and muted variants. Record example outputs separately from executed game tests. No review-only request performs writes.
- **SC3.** A creator can discover the examples through the offline guide. The examples distinguish Swift and AdaScript checks, and identify what requires a real player, timed capture or playback.

## Assumptions

The requested scope is the game creator's work in Studio. Team administration, publishing campaigns, imported example games and a generic persona are outside this improvement. A proposed effect is optional and must fit the genre and stated constraints.

## AdaEngine Design

### Scope and ownership

Extend the [existing game workflows](../029-studio-game-workflows/spec.md) under `Editor/Sources/AdaEditor/Assets/AgentSkills/`. Keep timing diagnosis in one self-contained entry. Add short decision checks to `ada-prototype`, `ada-game-systems`, `ada-balance`, `ada-level-design`, `ada-playtest`, `ada-game-qa` and `ada-game-polish`. Give `ada-3d-animation`, `ada-game-ui` and `ada-sound-design` their discipline-specific checks. Route from `ada-game-builder` and `ada-autonomous-studio`. Preserve the existing no-control-hints rule and authoring APIs.

Use compact searchable descriptions within the existing prompt budget. A separate copy of every source chapter would fragment the catalog. Putting every recommendation in the default builder would burden unrelated tasks. Desktop, mobile and browser share guidance and keep their current host limitations. No changes to Studio interface, game runtime, capture tools or deployment.

### Source and documentation

Use [kociden/sakurai-skill at 913dc46b](https://github.com/kociden/sakurai-skill/tree/913dc46b9dedc5e0b12e3834d25d684cf8213f87/skills/sakurai) as a conceptual reference. It is an unofficial summary. Write original guidance and examples, identify the source separately from the prior MIT adaptations and avoid importing text, transcripts, assets or tools. Do not attribute recommendations to the speaker as quotations.

Expand [AgentGameWorkflows.md](../../Editor/Documentation/AgentGameWorkflows.md) and its [AgentCatalog.md](../../Editor/Documentation/AgentCatalog.md) navigation. Cover the jump trace, landing or puzzle feedback and retry review. Update the agent tools reference and regenerate the existing offline catalog. Check the guide link, resource export, topic search, routing, native prompt size, scenario outputs and the offline documentation snapshot.
