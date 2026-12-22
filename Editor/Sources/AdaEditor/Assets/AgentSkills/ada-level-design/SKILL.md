---
name: ada-level-design
description: "Routes, pacing and checkpoints"
---

# Design a traversable level

Identify the player's goal, entry state and exit condition. Inspect the existing scene, camera, movement limits, units, collision and input before proposing distances. If scale is unknown, express a gap in measured player jumps or travel time and label the estimate. A layout request stays in chat.

## Walk the route before dressing it

Let a first-time player discover the action in a low-cost part of the actual route. Use framing, contrast and the result of acting to teach it. Repeat the same choice later with one new constraint. Observe whether the player recognizes it without coaching. If they miss a route, inspect the approach view before adjusting its difficulty or reward. Avoid adding instructional text over play.

Sketch a compact route from spawn to goal. For each beat give the player's choice, a landmark visible from the approach, the required action, and a way to recover. Introduce a mechanic safely, vary it under pressure, then give the player breathing room. Keep optional rewards and return paths legible.

For each gate, work backwards from the far side. Can every prerequisite be reached before the gate closes? Can an early spend, missed jump, death or reload leave a live player with no path forward? A ferry dock with two solutions needs a reachable favor on the near bank, a route back from the quest and a gate that accepts either outcome. Test leaving midway.

## Author and check when asked

Use ada-game-builder and ada-scene-authoring for the current Swift or AdaScript project. Use ada-csg only for supported geometry. Preserve authored parents, world placement and scene revisions. Group a route's landmarks, collision and triggers coherently. Keep temporary geometry confined to an agreed blockout.

Check the critical route, detour and checkpoint restart using the intended controls. Test approaching each landmark with the actual camera, including occlusion and misleading shortcuts. Use ada-visual-verification for visible Play. Report where the player started, what was attempted, expected and observed results, and what still needs human traversal. A top-down layout alone cannot prove reachability.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (team-level). See AgentSkills/NOTICE.md.
