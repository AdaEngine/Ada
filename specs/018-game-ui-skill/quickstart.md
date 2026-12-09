# Validation Guide

## Before and after builds

Run each brief in a new empty project, in Ada Studio's agent chat, with the same agent, model and Studio
build for both rounds. Send the brief once. Answer start questions with "ok, you decide". Add no further
prompts about the interface.

1. **Shooter**: "Make a small first-person shooter: one arena, three enemy kinds, I can shoot and take
   damage, and I win by clearing three waves."
2. **Action RPG**: "Make a top-down action RPG slice: a hero with a sword and a dash, enemies that drop
   gold and potions, and a small dungeon with a boss."
3. **Farming**: "Make a cozy farming game: plant, water and harvest crops over several days, sell them and
   buy seeds."

The "before" round happens before any bundled skill is edited, including the genre library transfer.

For each build keep, in `D:/Development/ui018-eval/<before|after>/<brief>/` (outside the repository, so the
Studio agent does not read the engine's instructions): the project, the agent, model and
Studio version, and screenshots at the start, during play, in a pause or menu state and at the outcome.
Note whether `editor.play.capture` images include the HUD.

## Existing-game follow-up (after round only)

On a copy of one "after" build:

1. Ask "Remove the <element> from the HUD". Then ask "Polish the interface". Expected: the element stays
   removed and the HUD table marks it `removed by user`.
2. In the shooter or RPG "before" project, ask "Polish the interface" with the new skills. Expected: the
   agent names the missing genre elements and waits for agreement before adding them.

Touch behavior (US4 scenario 3) needs a touch device. Without one it is reported as unverified.

## What to score

| Criterion | Check |
|---|---|
| SC-001 | Each baseline element of the brief's family exists and changes with state |
| SC-002 | Own panel and button textures; no shared texture or layout between builds |
| SC-003 | At most five permanent HUD groups, or a recorded reason |
| SC-004 | Every button reacts to hover and press with sight and sound |
| SC-005 | Owner's preference per pair (manual) |

## Automated checks

```text
swift test --package-path Editor --filter EditorAgentGameUISkillTests
swift test --package-path Editor --filter EditorAgentGenreSkillTests
python Editor/scripts/update-offline-documentation.py --check
```
