# Data Model

## HUD table (in the game's design document)

| Column | Rule |
|---|---|
| Element | One thing the player reads or presses |
| Reason | `genre`, `brief` or `mechanic: <name>` |
| Visibility | `always` or the condition that shows it |
| State source | The script field or component that drives it |
| Feedback | What changes visibly and audibly, or `none` |
| Status | `planned`, `delivered`, `removed by user`, `not buildable: <why>` |

An element removed by the user stays in the table so it is not added again.

## Interface art direction

Five lines: material; shapes and edges; color roles; icon style; one signature detail.
A flat look adds a sixth line with the reason.

## Genre-to-family map

Each of the 69 library genres appears exactly once. A mechanic may add an element from another family.

| Family | Genres |
|---|---|
| shooter | first-person-shooter, twin-stick-shooter, battle-royale, extraction, competitive-multiplayer, co-op |
| action-rpg | action-adventure, action-roguelite, action-rpg, character-action, soulslike, dungeon-crawler, metroidvania, beat-em-up, fighting, survivors-like, stealth, moba, mmo, traditional-roguelike, turn-based-jrpg, creature-collector |
| platform-arcade | platformer, puzzle-platformer, arcade-classic, endless-runner, shoot-em-up, parkour, rhythm, party-game |
| strategy | real-time-strategy, turn-based-strategy, tactical-rpg, tower-defense, city-builder, colony-sim, factory-automation, management-tycoon, auto-battler, level-maker |
| racing-sports | racing, arcade-sports, flight, sailing, skate-and-surf |
| puzzle-card-board | grid-puzzle, logic-puzzle, falling-block-puzzle, physics-puzzle, hidden-object, word-game, trivia-quiz, board-and-abstract, card-battler, roguelike-deckbuilder, async-multiplayer |
| life-sim-survival | farming-life-sim, cozy-cleanup, fishing, pet-raising, mining, survival-crafting, sandbox, idle-incremental |
| narrative | visual-novel, detective, point-and-click, walking-sim |
| horror | survival-horror |

`co-op`, `competitive-multiplayer`, `async-multiplayer` and `level-maker` describe a mode more than a
screen. When the brief joins one with another genre, the other genre's family applies.
