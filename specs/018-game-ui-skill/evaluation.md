# Evaluation: Game UI skill, spec 018

Run on 2026-12-09 on one Windows machine. Studio: Release build of branch `018-game-ui-skill`
(rebuilt at 16:55 after the corner-placement fix below; the first three after-builds ran on the build before that fix). Agent: Codex over ACP, model 6.1 Sol,
effort High, mode Auto review, one Studio process, version control None, each brief sent once.
Baseline ("before") builds and notes: `D:/Development/ui018-eval/before/` (`NOTES.md`).
After builds, notes and screenshots: `D:/Development/ui018-eval/after/` (`after-NOTES.md` one level up).

Briefs (identical to the baseline): first-person shooter with three enemy kinds and three waves; top-down
action RPG slice with sword, dash, gold and potion drops and a boss; cozy farming game over several days.

## What the evidence can and cannot show

- `editor.play.capture` and scene Play do not mount `UIComponent` overlays (see `ada-game-ui`, "capture note").
  Every HUD judgement below therefore comes from my screenshots of the project Run window, not from the
  agent's captures.
- Hover and press look and sound were not exercised pixel by pixel; the Run window was driven by mouse
  position and clicks only. Touch behavior (US4 scenario 3) was not tested: no touch device.
- One run per brief. A different run can differ; the scores are a sample, not a statistic.

## Results per build

| Build | HUD form | Skills read | Evidence |
| --- | --- | --- | --- |
| Shooter (`after/shooter/ArenaShooter`) | 3D geometry attached to the camera, because the overlay did not show in scene Play | game-ui, hud, recipes | `after/shooter/screens/` |
| Action RPG (`after/rpg/DungeonDash`) | native overlay `Hud.ui`, textured panels, menu | game-ui, hud, recipes | `after/rpg/screens/` |
| Farming (`after/farm/HomesteadDays`) | native overlay `Farm.ui`, paper textures, full-screen dashboard | game-ui, hud, recipes | `after/farm/screens/` |

## Scores

| Criterion | Shooter | RPG | Farming | Verdict |
| --- | --- | --- | --- | --- |
| SC-001 baseline elements present and reactive | Partial: health bar, wave and enemy pips, reticle with hit color; no pause or outcome screen seen | Yes: vitality with bar, dash state, gold, potions, progress, pause/defeat card; restart works | Yes: calendar, coins, goal progress, stall, tools, basket, sleep | Partly met |
| SC-002 own textures, no shared texture or layout | No: untextured geometry; lettering cropped to "TER" | Yes: its own panel frames | Partly: paper panels yes, buttons show a flat green rectangle, the button images do not appear | Not met |
| SC-003 at most five groups, or reason recorded | Yes (4) | Yes (4) | No: about seven groups visible at once; no recorded reason | Not met |
| SC-004 every button reacts to hover and press with sight and sound | n/a: no buttons | Declared in `Hud.ui` (`pointerEnter`, sound toggle); not confirmed on screen | Not confirmed; the button textures are not applied | Not verified |
| SC-005 owner prefers "after" in two of three pairs | Owner to judge | Owner to judge | Owner to judge | Open (manual) |

No control hint text appears on screen in any "after" build (FR-013); the baseline shooter and RPG each had a permanent control line.

## Existing-game follow-up (quickstart, US3)

- Copy of the RPG, "Remove the potions counter from the HUD.": a one-line edit to `HudSystem.ada` (the
  `POTIONS` part of the status line), build and HUD data checked, every other file unchanged. Met.
- Same copy, then "Polish the interface.": produced a broken HUD. All groups stacked in the screen center and
  overprinted each other (`after/rpg-edit/03-*.jpg`, `04-*.jpg`). The cause was my recipe: it taught a full-size
  `ZStack` with `flexibleFrame` alignment for corners, which in this layout system does not move a group to a
  corner (probe: the root shrank to 62 x 71 points in a 640 x 360 view). The agent followed the skill.
- Fix: the recipe now uses `FreeLayout` with `relativePosition` (positions measured: top-left 12.6/10.1,
  top-right 564/10.1, bottom-left 12.5/303), says not to use `ZStack` alignment, and a new test
  (`groupsStayInTheirCorners`) plus a bar-position check cover it. The earlier recipe tests checked bindings and
  widths but never position, which is how the defect got through.
- Re-run of "Polish the interface." on a fresh copy of the RPG with the rebuilt Studio
  (`after/rpg-edit2/screens/`): corners correct, no overlap, health bar, coin and potion icons, progress panel,
  centered result card, no hints. Met after the fix. The agent's own `HudTests.ada` reported a failure
  ("Right operand must be a number"); not investigated, and it could come from an idiom in the recipes such as
  `"" + wallet.coins`.
- Not run, so these quickstart checks have no evidence: "Polish the interface." on the baseline shooter and on
  the shooter "after" build; a removed element staying removed through a later "Polish the interface." (US1
  scenario 3; the re-run above used a fresh copy where potions were never removed, so its potion icon says
  nothing about this); the agent naming missing elements and waiting for agreement (US1 scenario 4).
  The tests added for these paths check the skill text and recipes, not an agent's behavior.

## Reading the results

1. On the skill as it was before the corner fix, the builds moved from text and sprite lettering with a permanent control line to panels, icons,
   bars and pause/outcome cards (RPG, farming), but did not reach every criterion.
2. The weakest build is the shooter. The agent dropped the native overlay because it did not appear in scene
   Play, so the HUD became geometry. The overlay-mounting gap (separate session, not part of this change) is the
   cause that matters most: until Play and captures mount overlays, an agent cannot verify a HUD and falls back.
3. Farming is overloaded (the group limit is a rule in the skill, and nothing checks it automatically). Its
   buttons use `textureButtonStyle` in `Farm.ui` but the textures did not appear in the Run window. The cause was
   not investigated: it may be the agent's use of the style, the recipe, or the runtime. No test applies a
   texture button style together with an action, hover and sound on one button, so this is a possible gap in the
   recipe tests, not a confirmed agent mistake.
4. The Windows folder picker could not be driven, so projects were created with `adastudio projects create`.
   That differs from the baseline only in how the folder was made.

## Known conflicts and limits found by the independent review

- The bundled example `side-scroller-3d` still shows a control-hint line in its HUD. Both game workflow skills
  now tell the agent not to copy it; the example itself is unchanged.
- The three after-builds ran on the skill before the corner fix, and before the added notes on hint lines and on
  `ada-visual-verification` capture advice. They were not re-run.
- Recipe tests do not check: that the damage flash lets clicks through, long values in the icon counter, or how
  separate recipe `.ui` files are composed into one `FreeLayout` root.

## Open for the project owner

SC-005: compare the screenshot pairs in `before/*/screens` and `after/*/screens`, and play the three builds.
