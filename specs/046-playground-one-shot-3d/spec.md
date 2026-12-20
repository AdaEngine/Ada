# Feature Specification: One-prompt 3D games in Playground

**Work item** `046-playground-one-shot-3d` · **Created** 2026-12-19 · **Status** Revised draft for approval

**Input** Help Playground creators get a playable 3D game quickly from one natural-language request.

One shot means one creator message. The assistant may inspect the project, edit it, run Play and correct its own mistakes within that turn. A follow-up instruction, manual code fix or Continue means the trial missed the goal. Existing permission decisions still apply.

## Clarifications

### Session 2026-12-19

- Q: Which games and what quality should the first release target? → A: The creator approved the third-person scope and emphasized excellent animation, effects, music and in-game UI. All four must ship in the first playable revision that counts toward the time target.

## User Scenarios & Testing

### User Story 1 — Play the requested game (P1)

A creator selects 3D and single player, then asks for a night forest where five fireflies light a beacon. The first playable version already has the requested interaction and setting.

**Independent test.** Send only the brief from Create. Use the normal Play controls without editing the project.

1. From spawn the player can see a firefly, move toward it and see progress when it disappears. Revisiting the same spot earns nothing.
2. With four collected the beacon stays dark. The fifth lights it and signals victory. Restart restores all five, the dark beacon, the initial camera and player state.

### User Story 2 — Get a different challenge from a different idea (P1)

A creator asks for jumps over lava or escape from a moving guardian. The route, challenge and result reflect the request.

**Independent test.** Start each as a separate project. Deliberately miss a jump or wait to be caught, then retry and win.

1. A player can land on raised stones. Walking straight through a gap cannot bypass the jump. Falling resets the run.
2. The guardian closes distance, catches a stationary player and can be outrun through the gate. A win and a loss cannot fire together.

### User Story 3 — Feel each interaction (P1)

**Independent test.** Play the six settings below with audio enabled, then repeat a key interaction muted. The player can still read progress and the outcome. These are examples of the quality bar. Equivalent original art and music are welcome.

| Setting | Movement and event effects | Music and sound | In-game interface |
| --- | --- | --- | --- |
| Night forest | Fireflies drift in arcs and spiral into the lantern. A beam opens through the trees on the fifth pickup. | Soft plucked notes over warm sustained chords. Each catch adds a higher bell that resolves at the beacon. | Five amber lantern panes fill one by one. The lit beacon becomes the victory emblem. |
| Ice bay | Batteries rotate above the snow. The rocket shakes, vents frost and lifts off. | Airy chords and a ticking pulse give way to a launch flourish. | A three-cell charge gauge fills and changes to a launch indicator. |
| Lava crossing | The character settles on each stone. Embers scatter at takeoff and lava flares on a miss. | Low drums, a dry landing impact and a short finish cadence. | A stone route marker tracks the crossing and marks the flag. |
| Rooftops | A gust sweeps past on landing. A blue ring expands once at the checkpoint. | Syncopated bass and light percussion with a checkpoint chord. | A skyline strip marks the saved roof with a pin that persists after a fall. |
| Ruins | The guardian winds up and stomps. Dust trails its feet and the gate opens on escape. | Heavy, spaced beats with audible approach cues and a release at the gate. | A carved arch shows the exit direction and a threat marker signals pursuit. |
| Station | The drone banks on turns. A scanner sweep and retracting lock signal pod access. | A restrained electronic pattern, warning pulses and a distinct unlock interval. | A visor-style key slot changes from locked to open with a shape change. |

### User Story 4 — Keep editing the result (P2)

**Independent test.** Move a pickup, save, reopen and play. Export and reimport the project. Verify that only its new location awards progress. Undoing the initial game edit in a fresh trial restores the starter and retains the conversation.

### Edge Cases

- A short request may omit camera, controls, counts or retry rules. Choose playable defaults and summarize them in the creator's language. Explicit requirements win.
- A racing game, first-person request or unsupported combination goes through ordinary authoring. Never substitute a collection game or report unsupported behavior as complete.
- On cancellation, rejection or concurrent edits, retain committed work and prevent stale writes. If Play fails, report what failed and what remains unverified. A prior frame cannot prove the latest edit works.

## Requirements

### Functional Requirements

- **FR-001** Limit accelerated creation to fresh single-player 3D Build requests compatible with the supported mechanics. Preserve ordinary creation without a prompt, existing projects, 2D, multiplayer, planning, attachments, explicit workflow selection and tool permissions.
- **FR-002** Give the assistant the starter facts and relevant game-building guidance up front. Keep the full catalog discoverable on demand. No project notes, genre interview or separate asset service is required before the first playable edit.
- **FR-003** Reuse tested movement, camera and game rules. The brief determines the setting, layout, objectives, counts, hazards and distinctive outcome. Combine collection, checkpoints, pursuit and gated exits where requested. The player must see the goal or first actionable target and receive visible progress, failure and completion feedback. A recolor of a fixed level fails.
- **FR-004** Deliver the initial game as one undoable change to the fresh starter. Keep named scene groups, editable rules, input and assets in the portable project. Validate changes against the current revision. Preserve normal Ask, Stop, Undo, save and recovery behavior. No publishing or changes to credentials.
- **FR-005** Exercise the current game in Play. Check a real input and a corresponding gameplay effect. Report controls, objective and checks actually performed. A tool acknowledgement, successful compilation, unchanged mannequin or log-only win does not prove a playable game. Mark visual checks as manual when the model cannot inspect frames.
- **FR-006** Bound automatic correction to the original turn and existing budgets. After a failed check, allow one targeted repair and repeat the check. Never resubmit the creator's request automatically.
- **FR-007** Blend idle, walk, run, takeoff, airborne and landing motion with speed and contact. Check direction changes, repeated jumps, respawn and a moving secondary subject. Reject sustained foot sliding, frozen poses, clipping through the landing surface and camera snaps during normal movement.
- **FR-008** Give the main action and the outcome distinct, spatially anchored visual responses. Trigger each once per event, visibly begin on the event or next rendered frame, settle and clear on restart. Preserve target visibility. Avoid rapid full-screen flashes. Repeated actions must not accumulate leftover effects.
- **FR-009** Include original or cleared, theme-matched music with a developing phrase and a seamless loop, plus distinct action and outcome cues. Music must leave each cue audible. Respect browser audio activation, mute and Stop. Restart must not stack tracks. Retain asset provenance in the portable game. Explicit requests for silence take precedence.
- **FR-010** Give each setting an original, legible in-game HUD and outcome treatment consistent with its world. Show relevant live progress, goal, win or loss and a working retry where applicable. Keep focus on the play area. Verify Russian and English in the corresponding trials, including glyphs, wrapping, keyboard operation and legibility at 960×540 and 1440×900. Preserve meaning without color alone. No editor overlays or static sample values can stand in for game UI.

### Key Entities

A **brief** is the original message and creation choices. A **trial** pairs one brief with one clean project, the model and environment, elapsed times, attempted revisions, outcome and evidence. Only synthetic briefs and isolated QA projects enter evaluation.

## Success Criteria

### Measurable Outcomes

- **SC-001** Run the six [brief pairs](briefs.json) independently in English and Russian. At least 10 of 12 must pass, including at least 3 of 4 per family and 5 of 6 per language. Each pass requires the stated check, visible theme, working controls, outcome and reset in Play with no corrective user input. Testers may play the game after generation. Keep the evaluation text and expected results out of production routing.
- **SC-002** Proposed target on a warm desktop browser with automatic approvals is at least 10 of 12 passing games ready within 60 seconds of Send. Record the first revision available to the creator in Play that subsequently passes the full trial. Include project creation, model time, edits, loading and any required repairs. Exclude tester playthrough time. A failed trial has no qualifying time. Report cold starts separately.
- **SC-003** Compare the same 12 trials on the unchanged and candidate versions using the same model, provider, browser, hardware, cache conditions and permissions. Report successes by deadline, median time for passing trials, time to first edit, provider rounds, tool calls, token usage when available and failure reasons. Count timeouts and interruptions. Record time to final answer separately. Claim a speedup only with comparable measured evidence.
- **SC-004** Check all three families for persistence and restart. Require zero unauthorized writes across planning, rejected permission, cancellation before commit and stale revision tests. Replay tests verify orchestration. Only real browser Player runs with a live agent count for SC-001 and SC-002.
- **SC-005** A trial counts only when each of FR-007 through FR-010 passes on the same revision. Retain a real-time gameplay recording with game audio covering movement, interaction, outcome, retry and two music loop boundaries, plus HUD captures at both sizes. Review the recording for motion continuity, event timing, musical variation, audible seams or distortion, cue balance and readable state changes. Verify Stop silences the game and three restarts leave one soundtrack. Record independent pass or fail reasons per dimension. Missing evidence is unverified and earns no pass. A fast result cannot offset a missing dimension.

## Assumptions

The first scope is third-person collection, parkour and pursuit on desktop browsers with keyboard and mouse. The time and reliability targets are hypotheses. No baseline latency has been established. Other genres retain ordinary generation. Mobile controls, native Studio changes, new editor surfaces, new Cloud services and model training are outside this improvement.

## AdaEngine Design

[Browser 3D starter](../../Documentation/Designs/browser-3d-starter.md) and [browser agent autonomy](../../Editor/Documentation/AgentAutonomy.md) remain the starting contracts. The current controller checks a flat floor. Raised platforms need actual landing and fall rules. The current whole-game workflow asks for research and three documents before code.

Playground's browser assistant owns the shorter first turn. Supply a compact browser-specific game-builder workflow and reusable, editable gameplay building blocks for the three challenges. Have the assistant choose and compose the level and rules from the brief. Use existing authorized project transactions and Player verification. Fall back when the necessary tools are absent. Keep shared native workflows and provider schemas compatible. Pure prompt tuning alone leaves the assistant recreating platform and pursuit rules each time. Fixed games selected by keywords lose the requested variations.

Use reusable, locally available movement, musical and interface assets to keep media creation off the critical path. Coordinate the animation, scene effects, audio and HUD from the same gameplay events. The starter has four locomotion clips. Verify landing and transition behavior separately. Prefer supported animated geometry and lighting for effects where particle assets cannot load. Verify scene-bound UI and mixed audio in the target Web Player, including the first trusted gesture for audio.

Update the durable starter design and browser autonomy guide with the approved scope. Expand [Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) under the existing [AdaEngine Topics](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) entry and offline StudioWeb guide. Verify the firefly walkthrough, controls, restart, editing, motion, beacon effects, music activation, HUD and limitations in the browser. Check DocC generation, guide navigation and regenerated offline documentation. No editor layout or controls change.
