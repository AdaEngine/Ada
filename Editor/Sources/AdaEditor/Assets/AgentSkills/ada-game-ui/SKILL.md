---
name: ada-game-ui
description: "In-game interface, HUD, menus, pause and outcome screens."
---

# Ada Game UI

A game's interface belongs to that game: it shows what this player needs now, looks made of the same stuff as the world, and answers when touched. A column of default text labels is none of those.

Ada Studio's own look is for the editor. Do not copy it into a game.

## Order of work

1. Read the game's art direction and mechanics (`DESIGN.md` or the project's notes, scenes, scripts). In an existing game, read the interface it already has and follow its style.
2. Load `ada-game-ui-hud` and write the HUD table.
3. Write the interface art direction.
4. Make the interface textures, icons and interface sounds together with the gameplay art, not after the game is finished.
5. Build from `ada-game-ui-recipes`, replacing the placeholder look with this game's.
6. Capture a gameplay frame and review it against the checklist below.

## HUD table

Put it in the design document before building anything:

| Element | Reason | Visibility | State source | Feedback | Status |
| --- | --- | --- | --- | --- | --- |

- **Element**: one thing the player reads or presses.
- **Reason**: `genre`, `brief` or `mechanic: <name>`. An element without a reason is not added.
- **Visibility**: `always`, or the condition that shows it.
- **State source**: the script field or component that drives it. Every element shows real game state; no sample numbers, dead bars or buttons that do nothing.
- **Feedback**: what changes visibly and audibly, or `none`.
- **Status**: `planned`, `delivered`, `removed by user` or `not buildable: <why>`.

An element the user removed stays in the table as `removed by user`, so it is not added again. An element whose mechanic the game does not have is left out.

**New game:** add the applicable genre baseline without being asked. **Existing game:** name the missing genre elements, say what each would show, and add them only after the user agrees.

## Interface art direction

Write five lines before any layout, derived from the game's own art direction:

1. **Material**: what the interface is made of (stitched leather, chalk on slate, a visor's projected glass).
2. **Shapes and edges**: corners, borders, silhouettes.
3. **Color roles**: surface, text, health, reward, danger, using the game's palette.
4. **Icon style**: size, outline, how much detail.
5. **Signature detail**: one thing that would not appear in another game.

Panels, buttons and icons are textured from assets made for this game or supplied by the user. Draw them with `ada-pixel-art` (`editor.sprite.generate`) when no image provider is configured. Resizable frames use cap insets so their corners stay undistorted. A flat or minimal look is a valid direction only when the user asked for it or the design gives a reason; add that reason as a sixth line.

There is no default palette, skin or screen layout. Two of your games must not end up with the same panels in the same places.

## Keep the screen readable

- At most five HUD groups are permanently visible during play. If the genre needs more, say why in the design document.
- Information that matters only sometimes is hidden until it matters: ammunition when no weapon is held, a boss bar before the boss.
- No control hints or instructions on the gameplay screen, not even temporary ones and not at the start of the game. Players learn controls by playing. A list of controls may live in the pause or settings menu. The objective line states progress or the current goal ("2 of 5 found"); it never tells the player how to act or which key to use.
- No game title on the screen during play.
- No panel or decoration that carries no information.
- No emoji or font symbols as icons; draw icons.
- An interaction prompt names the action available on a nearby object ("Open", "Talk") and nothing more. On-screen touch controls are controls, not hints.
- Give elements different weight. Health that kills the player is not styled like a coin count.
- Keep the player and the center of play uncovered.
- Long values and translated text must not overflow or push other elements into the play area: give text a fixed width and a line limit.

## Respond to the player

At the busiest moment, check which signal wins attention. Keep the next actionable object distinct from scenery and the HUD. A reward flourish must leave a simultaneous hazard or placement target readable. Compare at play scale with sound muted and motion reduced. Pair color changes with a shape, icon or value. Preserve the game's art direction.

- Buttons have normal, hover, pressed, focused and disabled appearances where the state applies, with a short sound for pointer entry and another for activation. The current texture button style shows one image for both hover and keyboard focus.
- On touch there is no hover: press feedback alone must be complete, and nothing essential may depend on hover.
- Damage, healing, a reward and a resource running low each change the related element visibly. Damage and reward are also heard.
- The game stays fully usable with sound muted.
- Motion comes from script-driven values (size, offset, opacity); there are no built-in transitions.

## Pause and outcome

Add a pause menu (resume, restart, volume, quit where the platform allows it) and, when the game can be won or lost, an outcome screen with restart.

## Review before calling it done

Capture a gameplay frame with the HUD (`ada-visual-verification`). Where the host offers a reviewer with a fresh context, give it the frame and this list; otherwise review it yourself and report it as a self-check. Any "yes" is a defect to fix, or to justify in the design document:

1. Are more than five HUD groups permanently visible?
2. Does a panel or decoration carry no information?
3. Is a title on screen during play, or any control hint or instruction? (A design note cannot justify a hint.)
4. Is an emoji or font symbol used as an icon?
5. Are there plain rectangles where the direction calls for textures?
6. Does every element sit in the same box with the same spacing, whatever its importance?
7. Does something cover the player or the center of play?
8. Is text or an icon hard to read against the scene?
9. Is there a value on screen that does not follow the game state?
10. Is there a button that does not react to hover and press?

AdaUI overlays attached with a `UIComponent` are part of every game frame, in scene Play, the project Run window and `editor.play.capture`, so review the HUD from a captured frame. An AdaScript `@view` entry is not captured, and an older Studio build may not draw overlays in captures. If the capture shows no HUD, do not replace it with sprites or 3D lettering: keep the AdaUI interface, verify it with the project's own checks (tests on the bound values, `ui.capture_node_screenshot` where the host offers it), mark every visual item above as **manual**, and tell the user to run the project to look at it.
