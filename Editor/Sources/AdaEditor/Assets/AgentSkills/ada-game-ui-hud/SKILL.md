---
name: ada-game-ui-hud
description: "Baseline HUD elements per game genre, with the genre-to-family map. Load while writing a game's HUD table."
---

# HUD Baselines by Genre

Use this to fill the HUD table described in `ada-game-ui`. A baseline element is added when its mechanic exists in this game; it is not a reason to invent the mechanic. The brief and the game's mechanics can add elements or remove them.

## Baselines

| Family | Baseline, applied when the mechanic exists |
| --- | --- |
| shooter | health, ammunition and weapon, aim reticle, hit direction, minimap or compass for navigable levels, objective |
| action-rpg | health, secondary resource, ability or potion slots with cooldown, enemy and boss health, experience, interaction prompt, inventory screen |
| platform-arcade | lives or health, score or collectibles, progress or timer |
| strategy | resources, selection panel, build or command palette, minimap when the map exceeds the screen, wave or time controls |
| racing-sports | speed, position or score, lap or time, track map, countdown |
| puzzle-card-board | goal, turn or move count, hand or deck, undo and restart |
| life-sim-survival | time and day, currency, tool bar, needs bars |
| narrative | dialogue box with speaker, choices, journal or clues, interaction prompt |
| horror | interaction prompt and a deliberately minimal status, preferably shown in the world |

## Every game

- A pause menu: resume, restart, volume, and quit where the platform allows it.
- An outcome screen with restart, when the game can be won or lost.

## Genre overrides

The family baseline is a start. These genres need a different core, and the baseline items that do not fit them drop out:

- **fighting**: round timer, both fighters' health, super meter, round wins; no experience, inventory or interaction prompt.
- **turn-based-jrpg**: party status, a command menu and the turn order; no real-time cooldown row.
- **metroidvania**: a map screen that shows explored rooms, plus the ability and key icons the player has found.
- **rhythm**: combo, accuracy or score and a hit-quality readout; no health unless the game fails the player by it.
- **stealth**: a detection meter or alert state for nearby watchers.
- **flight**: speed, altitude and heading, plus the target or waypoint marker.
- **idle-incremental**: the main counter, its rate per second and an upgrade list.

## Genre map

- shooter: first-person-shooter, twin-stick-shooter, battle-royale, extraction, competitive-multiplayer, co-op
- action-rpg: action-adventure, action-roguelite, action-rpg, character-action, soulslike, dungeon-crawler, metroidvania, beat-em-up, fighting, survivors-like, stealth, moba, mmo, traditional-roguelike, turn-based-jrpg, creature-collector
- platform-arcade: platformer, puzzle-platformer, arcade-classic, endless-runner, shoot-em-up, parkour, rhythm, party-game
- strategy: real-time-strategy, turn-based-strategy, tactical-rpg, tower-defense, city-builder, colony-sim, factory-automation, management-tycoon, auto-battler, level-maker
- racing-sports: racing, arcade-sports, flight, sailing, skate-and-surf
- puzzle-card-board: grid-puzzle, logic-puzzle, falling-block-puzzle, physics-puzzle, hidden-object, word-game, trivia-quiz, board-and-abstract, card-battler, roguelike-deckbuilder, async-multiplayer
- life-sim-survival: farming-life-sim, cozy-cleanup, fishing, pet-raising, mining, survival-crafting, sandbox, idle-incremental
- narrative: visual-novel, detective, point-and-click, walking-sim
- horror: survival-horror

`co-op`, `competitive-multiplayer`, `async-multiplayer` and `level-maker` describe a mode more than a screen. When the brief joins one with another genre, the other genre's family applies.

## When the genre does not fit

For a game that joins genres, start from the family of the main loop and add elements from the others only for mechanics the game really has. For a game that matches no family, derive the list from its mechanics (what can run out, what is being collected, what can kill or end the round, what the player chooses between) and say that you did.
