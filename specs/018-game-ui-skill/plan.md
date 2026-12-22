# Implementation Plan: Game UI That Belongs to the Game

**Branch**: `018-game-ui-skill` | **Date**: 2026-12-08 | **Spec**: [spec.md](spec.md), approved revision `af6203e3…952e`

## Summary

Bring the genre library onto `main`, add three bundled skills for in-game interfaces, point the
game-building workflows at them, and prove every recipe with tests. Judge the result by building three
games before and after. No engine or AdaUI code changes.

## Technical Context

**Language/Version**: Markdown skills; Swift 6.2 tests (toolchain 6.3.1 on Windows); one JavaScript summary map

**Primary Dependencies**: AdaUI `.ui` scenes, AdaScript, the bundled skill store, sprite and sound generators

**Storage**: Files under `Editor/Sources/AdaEditor/Assets/AgentSkills/`

**Testing**: Swift Testing in `Editor/Tests/AdaEditorTests/`; `Editor/WebUI` tests; offline documentation check

**Target Platform**: Desktop and mobile Studio hosts

**Constraints**: `editor.skills.read` returns only `SKILL.md`, so reference material must be its own skill

**Scale/Scope**: 3 new skills, 2 edited workflows, 69 genres mapped to 9 families, 6 recipes

## Constitution Check

| Principle | Result |
|---|---|
| Approved behavior | Pass. Spec revision approved by the owner on 2026-12-08. |
| Engineering evidence | Pass. Tests are written first; recipes run through production AdaUI and AdaScript paths. |
| Contributor and user experience | Pass. A guide with a worked example ships in the same change. No Studio screen design changes. |
| Governance | Pass. No rule changes. |

Re-checked after design: still passing.

## Design

| Skill | Content | Loaded |
|---|---|---|
| `ada-game-ui` | Order of work, HUD table, interface art direction, restraint rules, feedback rules, review checklist | Every HUD or menu task |
| `ada-game-ui-hud` | Family baselines and the genre-to-family map | When the HUD table is written |
| `ada-game-ui-recipes` | Six working recipes, limits of current UI features | When building |

Required content is fixed in [contracts/skill-contract.md](contracts/skill-contract.md); the map is in
[data-model.md](data-model.md). Decisions and open technical risks are in [research.md](research.md).

## Order of Work

1. **Baseline** (blocks every skill edit): build the three briefs from [quickstart.md](quickstart.md) with
   the current Studio.
2. **Worktree**: create `.claude/worktrees/ui018` on `018-game-ui-skill` from `main`, move this work item
   there and register it again with the same approved spec hash. The main checkout keeps its unrelated edits.
3. **Genre library**: apply `f0a4b71c` without committing; make the existing skill consistency test skip
   plain files such as `NOTICE.md`.
4. **Red, then Green** per story: tests first, then skill text.
5. **Documentation, validation, independent review.**
6. **After builds** and the owner's comparison.

## Risks

| Risk | Handling |
|---|---|
| A script may not be able to export a list of objects for minimap markers | The minimap recipe uses a fixed pool of marker fields unless a test shows lists work |
| Button sounds depend on a UI action writing a component that a system reads | Covered by a world-level test before the recipe text is final |
| A play capture may not include the HUD overlay | Observed during the baseline. If so, the skill uses node screenshots or marks the check manual |
| The main checkout has uncommitted edits to `en.json`, `ru.json`, `catalog.json` and the offline generator | Work in a worktree; regenerate the catalog when merging |
| One run per brief is noisy | Same prompt, model and Studio build; the result is read as direction only |

## Project Structure

```text
specs/018-game-ui-skill/        spec, plan, research, data-model, contracts, quickstart, tasks
```

## AdaEngine Validation

**Owned paths**:

- `Editor/Sources/AdaEditor/Assets/AgentSkills/ada-game-ui{,-hud,-recipes}/SKILL.md`
- `Editor/Sources/AdaEditor/Assets/AgentSkills/{ada-game-builder,ada-autonomous-studio}/SKILL.md`
- Files added or changed by `f0a4b71c` (82 files: genre skills, notices, design, plan, guide, test)
- `Editor/Tests/AdaEditorTests/{EditorAgentGameUISkillTests,EditorAgentExampleTests}.swift`
- `Editor/WebUI/src/skill-presentation.js`, `Editor/Sources/AdaEditor/Assets/Localization/{en,ru}.json`
- `Editor/Documentation/{AgentGameUI,AgentCatalog}.md`, `Editor/Documentation/AgentGuides/agent-tools.md`
- `Editor/scripts/update-offline-documentation.py`, `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json`
- `Documentation/Designs/agent-genre-skills.md`

**Red and Green command**:
`swift test --package-path Editor --filter EditorAgentGameUISkillTests`
Red is a failed expectation (skills and recipes absent), not a build error.

**Other checks**: filters `EditorAgentGenreSkillTests`, `EditorAgentExampleTests`,
`EditorAgentMediaGenerateTests`; the `Editor/WebUI` test script;
`python Editor/scripts/update-offline-documentation.py --check`;
`python script/check_contribution.py run --task 018-game-ui-skill --stage review`.

**Platform evidence**: Windows locally. macOS and mobile hosts are covered by CI or reported unverified.

**Documentation**: article `Editor/Documentation/AgentGameUI.md`, user navigation `AgentCatalog.md`, with an
additional link from `AgentGuides/agent-tools.md`; its example is one of the tested recipes.

**Review handoff**: spec, plan, tasks, diff, validation report and the before/after screenshots.
