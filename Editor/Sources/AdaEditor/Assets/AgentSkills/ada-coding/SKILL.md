---
name: ada-coding
description: Implement and validate Swift, AdaScript, shader, and project-file changes in Ada projects, with a required code layout (one responsibility per file, layers, size limits, balance numbers in Config).
allowed-tools: editor.adascript.context, editor.adascript.check, files.read, files.write, terminal, editor.gravity.diagnostics, editor.gravity.completion, editor.gravity.hover, editor.gravity.definition
---

# Ada Coding

- Identify whether the project is AdaScript-only or SwiftPM-backed before selecting commands.
- Follow existing neighboring code, component registrations, plugins, and generated-source contracts.
- For AdaScript, use project diagnostics and the in-process AdaScript build. Do not invent Swift-only APIs.
- Keep AdaScript style diagnostics clean: spaces around binary operators and after
  commas/colons, one statement per line, and blank lines between types and functions.
  Read `editor.gravity.diagnostics` after edits and fix `adascript-lint` warnings
  before finishing. On desktop/CI run
  `adastudio validate --project <directory> --lint strict --format json` to reject
  style violations.
- For `.ada` and `.gravity` source, use the Gravity LSP skill and editor Gravity tools for diagnostics, completion, hover, and definitions. Keep Swift source on SourceKit-LSP.
- For Swift, use the project package model and the narrowest applicable build or test.
- Preserve unrelated edits and report exact validation scope. Build output is not proof of runtime behavior when the change affects rendering or interaction.

## AdaScript rules and contracts

Before the first patch and after a stale response or resumed run, request the exact symbol from
`editor.adascript.context` (web action `context` under `editor_adascript` when advertised).
Use the reported policy and compiler support. Never change the project policy or assume a legacy host supports annotations.

- `auto` is the default. Start new gameplay rule files and new callers of contracted rules with `@contracts` before declarations. Keep unrelated code untouched.
- `project` checks all files. Write the conditions without a redundant marker.
- `off` overrides file markers. Keep existing annotations, add none and still run ordinary draft checks and tests.
- If support or policy is unknown, refresh project facts before generating annotations. Strict typing is independent.

List input and output examples first. Express caller obligations with `@requires` and guarantees at every normal return with `@ensures`.
For damage, test (5, 2) -> 3, (5, 7) -> 0, (5, -1) -> 5 and (0, 1) -> 0. Negative damage is allowed.

~~~ada
@contracts
@requires(health >= 0)
@ensures(result >= 0)
@ensures(result <= health)
@pure
@noAlloc
func damage(health: Int, amount: Int) -> Int {
    if (amount <= 0) { return health; }
    if (amount >= health) { return 0; }
    return health - amount;
}
~~~

Use `@pure` only for helpers independent of external state and effects. Use `@noAlloc` only when helpers also avoid script heap construction.
Keep ECS writes in the owning loop. Check the full proposed files together with `editor.adascript.check` and the current revision before saving.
Fix proven violations. For unverified obligations, add a justified guard or report the missing fact. Never weaken a condition just to pass.
All contract checks happen at compile time. Build and execute the examples separately.

## Code layout (required for every new game)

Decide the layout before the first line of code and write it into `DESIGN.md` under "Technical choices" as a table of path and responsibility. Change the table when the layout changes. A game that is one big `Main.ada` (or `Game.ada`, `Game.swift`) is a defect; split it before adding more.

- **One file, one responsibility.** One `@system` class per file, named after it (`FlightSystem.ada`). One component per file, or a few closely related ones. No catch-all files.
- **Folders by layer.** `Sources/Config.ada` (or `Config/`), `Sources/Components/` (data only: `@component` structs), `Sources/Systems/` (behavior), `Sources/Rules.ada` or `Sources/Rules/` (pure functions with no ECS access), `Sources/UI/` (HUD scriptables and text), `Tests/`, `Generators/` (sources for `editor.audio.generate` and the other generators, saved as `.txt` so they are not compiled into the game; `Tools/` is reserved for Studio tools), `Assets/`.
- **Size limits.** A file stays under about 120 lines (split above 200), a function under 30 lines, a system's `update` under 40 lines. When a limit is crossed, extract a rule into `Rules`, not a comment.
- **Numbers and names live in `Config`.** Speeds, gravity, sizes, timings, spawn distances, phase constants and score steps are `Config.name`, never literals in a system. A literal is allowed only for 0, 1 and obvious axis math.
- **State lives in data.** Use `@component` for per-entity state and for shared round state (phase, score, best) on one "Game" entity read with `@query`; not script globals or `static var` caches. `@resource` structs work too and are bound with `@res`; every declared resource exists from the start, whatever `autoInsert` says. Prefer components when a scene should author the data or a test must read it, because `TestWorld` cannot read resources. Keep per-frame requests (input intent, sound cues) in small components so systems stay independent.
- **Order systems explicitly** with `@before(id:)`/`@after(id:)`. Only one system reads `Input` (bound with `@res(optional: true)` and an `available()` check); the rest read an intent component, which also makes the game testable.
- **Naming.** Systems end in `System`; components are singular nouns (`Player`, `Obstacle`); stable ids are `game.thing`; files match the type they hold.
- **Tests.** Put game rules in pure functions and cover them with `@test` in `Tests/`; run the schedule in `TestWorld` (it has no `Input`, so replace the intent component with `world.insert`). Read `editor.examples.read` with id `side-scroller-3d` once for this layout in a working game.

For Swift or SwiftPM projects apply the same rules through the project's `AGENTS.md`: create or extend it at the project root with the layer folders, the size limits above, where constants live, the build and test commands, and "no catch-all files"; then follow it. Targets and folders mirror the layers (`Components`, `Systems`, `Config`, `UI`).
