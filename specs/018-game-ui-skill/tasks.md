# Tasks: Game UI That Belongs to the Game

**Input**: [spec.md](spec.md), [plan.md](plan.md), [data-model.md](data-model.md),
[contracts/skill-contract.md](contracts/skill-contract.md), [quickstart.md](quickstart.md)

Paths under `AgentSkills/` mean `Editor/Sources/AdaEditor/Assets/AgentSkills/`. The test file
`EditorAgentGameUISkillTests.swift` is in `Editor/Tests/AdaEditorTests/` and is shared, so its tasks are
not parallel.

## Phase 1: Setup

- [x] T001 Record the three "before" builds per `specs/018-game-ui-skill/quickstart.md` into `D:/Development/ui018-eval/before/`, noting whether play captures include the HUD (SC-001 to SC-005). Done 2026-12-09; outcome screens were not captured
- [x] T002 Create the worktree `.claude/worktrees/ui018` on `018-game-ui-skill`, move `specs/018-game-ui-skill/` there, register it with `spec-kit start` and the same approved spec hash, and declare owned paths and documentation from `plan.md`

## Phase 2: Foundation

- [x] T003 Apply commit `f0a4b71c` without committing, including `Documentation/Designs/agent-genre-skills.md` and `AgentSkills/NOTICE.md` (FR-001)
- [x] T004 Make `skillsAreConsistent` skip plain files in `Editor/Tests/AdaEditorTests/EditorAgentExampleTests.swift`, then run `EditorAgentGenreSkillTests`, `EditorAgentExampleTests` and `EditorAgentMediaGenerateTests` (FR-001)

## Phase 3: User Story 1, expected HUD (P1)

**Independent test**: the three skills are discoverable, every genre has one family, workflows route to them.

- [x] T005 [US1] Write failing tests in `EditorAgentGameUISkillTests.swift`: three skills listed and readable; each of the 69 genres mapped exactly once; both workflows name `ada-game-ui`; no HUD route to `ada-ui-forms` (FR-002, FR-003, FR-005); record TDD Red
- [x] T006 [P] [US1] Write the order of work, HUD table rules and new-versus-existing rule in `AgentSkills/ada-game-ui/SKILL.md` (FR-004, FR-007, FR-008)
- [x] T007 [P] [US1] Write family baselines, shared screens and the genre map in `AgentSkills/ada-game-ui-hud/SKILL.md` (FR-005, FR-006)
- [x] T008 [US1] Create `AgentSkills/ada-game-ui-recipes/SKILL.md` with its frontmatter and the list of unavailable features (FR-017)
- [x] T009 [US1] Route HUD and menu work in `AgentSkills/ada-game-builder/SKILL.md` and `AgentSkills/ada-autonomous-studio/SKILL.md`, adding the HUD table to the design document's UI section (FR-003, FR-004); replace the `ada-game-builder` line "Show the objective and controls where the player needs them", which contradicts FR-013; record TDD Green
- [x] T010 [US1] Add localized summaries for the three skills in `Editor/WebUI/src/skill-presentation.js` and `Editor/Sources/AdaEditor/Assets/Localization/{en,ru}.json`, then run the `Editor/WebUI` tests and localization check (FR-002)

## Phase 4: User Story 2, the game's own look (P1)

**Independent test**: the textured recipe builds its own sprites and loads them with cap insets.

- [x] T011 [US2] Add a failing test for the textured panel and button recipe and for the icon counter in `EditorAgentGameUISkillTests.swift` (FR-016)
- [x] T012 [US2] Write both recipes with sprite scripts in `AgentSkills/ada-game-ui-recipes/SKILL.md` (FR-010, FR-012, FR-016)
- [x] T013 [US2] Add the interface art direction and texture rules to `AgentSkills/ada-game-ui/SKILL.md`, including following a project's existing interface style (FR-009, FR-010, FR-012)
- [x] T014 [US2] Put interface textures, icons and sounds into milestone M2 in `AgentSkills/ada-autonomous-studio/SKILL.md`, keeping the phrases `skillsAreConsistent` requires (FR-011)

## Phase 5: User Story 3, readable screen (P2)

**Independent test**: resource bar and minimap recipes follow their values; the rules are in the skill.

- [x] T015 [US3] Add failing tests for the resource bar and the marker minimap, including clamping and a probe of list-of-object export, in `EditorAgentGameUISkillTests.swift` (FR-016)
- [x] T016 [US3] Write both recipes in `AgentSkills/ada-game-ui-recipes/SKILL.md`, choosing the marker approach the probe supports (FR-016)
- [x] T017 [US3] Add the five-group limit, forbidden elements and the review checklist to `AgentSkills/ada-game-ui/SKILL.md` (FR-013, FR-018)

## Phase 6: User Story 4, response (P2)

**Independent test**: pointer entry and activation start sounds; the damage flash comes and goes.

- [x] T018 [US4] Add failing world-level tests for button sounds and the damage flash in `EditorAgentGameUISkillTests.swift` (FR-014, FR-015, FR-016)
- [x] T019 [US4] Write both recipes in `AgentSkills/ada-game-ui-recipes/SKILL.md` (FR-014, FR-015, FR-016)
- [x] T020 [US4] Add button state, touch, muted-play, long or localized text and event feedback rules to `AgentSkills/ada-game-ui/SKILL.md` (FR-014, FR-015); record TDD Refactor

## Phase 7: Documentation, validation, evaluation

- [x] T021 [P] Write `Editor/Documentation/AgentGameUI.md` with one tested recipe and the limits; link it from `Editor/Documentation/AgentCatalog.md` and `Editor/Documentation/AgentGuides/agent-tools.md`
- [x] T022 [P] Add the interface guidance section to `Documentation/Designs/agent-genre-skills.md`
- [x] T023 Add `AgentGameUI` to `Editor/scripts/update-offline-documentation.py`, regenerate `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json` and run its check
- [ ] T024 Run `python script/check_contribution.py run --task 018-game-ui-skill --stage review`, then converge the diff against `specs/018-game-ui-skill/spec.md`
- [x] T025 Build Studio from the worktree and record the three "after" builds into `D:/Development/ui018-eval/after/`, then run the existing-game follow-up from `specs/018-game-ui-skill/quickstart.md`
- [x] T026 (SC-005 left to the owner) Score SC-001 to SC-004 in `specs/018-game-ui-skill/evaluation.md` and ask the owner for SC-005
- [ ] T027 Independent review in a separate context, fix findings, then `verify --stage done`

## Dependencies

T001 blocks every task that edits a skill (T003 onward). T003 blocks T005, T007 and T009. US1 comes
first because it creates the skills the later stories fill. US2 to US4 each edit the same recipe and test
files, so they run one after another. T025 needs all earlier tasks.

## Parallel Opportunities

T006 with T007; T021 with T022.

## Implementation Strategy

US1 alone is useful: the genre HUD appears and is routed correctly. US2 is the visible improvement.
US3 and US4 follow.
