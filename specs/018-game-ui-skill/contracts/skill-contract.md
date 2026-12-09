# Skill Content Contract

## `ada-game-ui`

Order of work:

1. Read the game's art direction and mechanics.
2. Load `ada-game-ui-hud` and write the HUD table. New game: add the applicable baseline. Existing game:
   propose missing elements and wait.
3. Write the interface art direction.
4. Make interface textures, icons and interface sounds in the art milestone.
5. Build from `ada-game-ui-recipes`, replacing the placeholder look.
6. Capture a gameplay frame and review it.

Review checklist. Any "yes" is a defect to fix or to justify in the design document:

1. More than five HUD groups are permanently visible.
2. A panel or decoration carries no information.
3. A title stays on screen during play, or a control hint or instruction appears there at all (a design note cannot justify a hint).
4. An emoji or font symbol is used as an icon.
5. Plain rectangles appear where the direction calls for textures.
6. Every element sits in the same box with the same spacing, whatever its importance.
7. Something covers the player or the center of play.
8. Text or icons are hard to read against the scene.
9. A value on screen does not follow the game state.
10. A button does not react to hover and press.

Review is done by a reviewer with a fresh context where the host offers one, otherwise it is reported as a
self-check. Without a usable frame, each item is reported as manual.

## `ada-game-ui-hud`

The family baselines from FR-005, the shared pause and outcome screens from FR-006, and the map from
`data-model.md`.

## `ada-game-ui-recipes`

| Recipe | A test proves |
|---|---|
| Resource bar | Changing the value changes the fill width |
| Icon counter | The count text follows the value; the icon resolves |
| Textured panel and button | Sprites generate from the recipe; the scene loads them with cap insets |
| Button sounds | Pointer entry and activation each raise their own cue and start an `AudioSource` |
| Marker minimap | Changing a marker position moves it; out-of-range input is clamped |
| Damage flash | The overlay appears on damage and disappears after its time |

Each recipe has a `.ui` block, the script it needs and one line saying the look is a placeholder.
The skill lists what is unavailable: font choice, built-in transitions, a minimap that renders terrain.
