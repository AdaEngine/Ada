# Feature Specification: Game UI That Belongs to the Game

**Feature Branch**: `018-game-ui-skill`

**Created**: 2026-12-08

**Status**: Draft

**Kind**: Improvement of the bundled Ada Studio agent skills

**Input**: User description: "Make the UI an agent builds more human and game-like. Today it is overloaded, repeats one universal style that clashes with the game, uses no textures, misses elements the genre implies (health bar, minimap), and does not react to the pointer with animation or sound."

## Context

Facts read from the current checkout:

- `ada-autonomous-studio` routes "HUD, menus, forms" to `ada-ui-forms`. That skill covers forms shown in chat and tells the agent not to write `.ui` files.
- The art milestone asks for gameplay sprites and sounds. It asks for no interface textures or icons, and interface work comes last.
- The only bundled playable example has a HUD made of four text labels.
- A library of 69 genre skills with art-direction rules exists on `feature/agent-genre-skills` (commit `f0a4b71c`) and is not on `main`. It says very little about HUD contents. The commit applies to `main` without conflicts.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - The expected HUD is there without asking (Priority: P1)

A person asks for a game in a genre. The result already has the interface that genre implies, connected to the real game state.

**Why this priority**: People currently have to request health bars and similar basics one by one.

**Independent Test**: Give the agent a one-line shooter brief and inspect the design document and the running game.

**Acceptance Scenarios**:

1. **Given** a brief for a new game, **When** the agent writes the design document, **Then** it lists every HUD element with the reason (genre, brief or mechanic), when it is visible, what value drives it and how it reacts.
2. **Given** that list, **When** the game is played, **Then** each element changes with the state it shows.
3. **Given** the user removed an element from the list, **When** the agent continues, **Then** it does not add the element back.
4. **Given** an existing game, **When** the user asks for unrelated or general UI work, **Then** the agent names the missing genre elements and adds them only after the user agrees.
5. **Given** a genre element whose mechanic the game does not have, **When** the list is written, **Then** the element is left out.

---

### User Story 2 - The interface looks like this game (Priority: P1)

Panels, buttons and icons share the material, shapes and colors of the game's world.

**Why this priority**: One universal flat style with a different accent color is the most visible sign of generated UI.

**Independent Test**: Build two games of different genres and compare their HUD screenshots.

**Acceptance Scenarios**:

1. **Given** a game with an art direction, **When** the agent starts UI work, **Then** it first writes an interface art direction: material, shape and edge treatment, color roles, icon style and one signature detail.
2. **Given** that direction, **When** panels, buttons and icons are made, **Then** they use textures created for this game or supplied by the user, and resizable frames keep their corners undistorted.
3. **Given** the user asked for a flat or minimal look, **When** the interface is built, **Then** that choice is recorded with its reason and honored.
4. **Given** the art milestone, **When** it is complete, **Then** the interface assets exist together with the gameplay art.

---

### User Story 3 - The screen stays readable (Priority: P2)

During play the screen shows what the player needs now and little else.

**Why this priority**: Overload hides the game behind its own interface.

**Independent Test**: Count the permanently visible HUD groups in a gameplay frame.

**Acceptance Scenarios**:

1. **Given** normal gameplay, **When** a frame is captured, **Then** at most five HUD groups are permanently visible, or the design document explains why the genre needs more.
2. **Given** information that matters only sometimes, **When** it is not relevant, **Then** it is hidden.
3. **Given** any moment of gameplay, including the first, **When** a frame is captured, **Then** it shows no control hints or instructions, not even temporary ones.

---

### User Story 4 - Controls and events respond (Priority: P2)

Pointing at and pressing a control is seen and heard, and important changes are noticeable.

**Why this priority**: Silent, static controls feel like a web form.

**Independent Test**: Hover and press every button, then take damage and collect a reward.

**Acceptance Scenarios**:

1. **Given** a pointer device, **When** the pointer enters a button, **Then** the button visibly changes and a short sound plays.
2. **Given** any device, **When** a button is activated, **Then** it shows a pressed state and plays a sound.
3. **Given** a touch device, **When** there is no hover, **Then** press feedback alone is complete and nothing essential depends on hover.
4. **Given** damage, a reward or a resource running low, **When** it happens, **Then** the related HUD element reacts visibly, and damage and reward are also heard.

### Edge Cases

- The brief joins genres or matches none: the agent derives the list from the mechanics and says so.
- No image provider is configured: the agent draws interface textures with the scripted generators.
- An element or effect cannot be built with current UI features (chosen font family, built-in transitions, a minimap that renders terrain): the agent reports it as not delivered. It does not present a placeholder as the finished element.
- A gameplay frame with the HUD cannot be captured: the visual checks are marked manual and are not reported as passed.
- The project already has its own interface style: new elements follow it.
- Long values or localized text must not overflow or cover the play area.
- The game must stay fully usable with sound muted.

## Requirements *(mandatory)*

### Functional Requirements

**Foundation and routing**

- **FR-001**: The genre skill library from commit `f0a4b71c` MUST be brought onto `main` with its attribution notices, user documentation and tests. Other work on that branch is out of scope, except a test fix that the library's tests turn out to need.
- **FR-002**: A bundled skill `ada-game-ui` MUST be listed and readable wherever bundled skills are, with a short localized summary in the web skill list.
- **FR-003**: `ada-game-builder` and `ada-autonomous-studio` MUST send HUD and menu work to `ada-game-ui`. `ada-ui-forms` MUST be referenced only for forms in chat.

**HUD contents**

- **FR-004**: The design document MUST contain the HUD table described in User Story 1.
- **FR-005**: `ada-game-ui` MUST give a baseline for the genre families below, and every genre in the library MUST map to a family.

| Family | Baseline, applied when the mechanic exists |
|---|---|
| Shooters | health, ammunition and weapon, aim reticle, hit direction, minimap or compass for navigable levels, objective |
| Action, RPG, roguelite, soulslike | health, secondary resource, ability or potion slots with cooldown, enemy and boss health, experience, interaction prompt, inventory screen |
| Platformers, arcade, runners | lives or health, score or collectibles, progress or timer |
| Strategy, builders, factory, tower defense | resources, selection panel, build or command palette, minimap when the map exceeds the screen, wave or time controls |
| Racing and sports | speed, position or score, lap or time, track map, countdown |
| Puzzle, card, board | goal, turn or move count, hand or deck, undo and restart |
| Farming, cozy, survival, simulation | time and day, currency, tool bar, needs bars |
| Narrative and detective | dialogue box with speaker, choices, journal or clues, interaction prompt |
| Horror | interaction prompt and a deliberately minimal status, preferably shown in the world |

- **FR-006**: Every game family MUST also include a pause menu (resume, restart, volume, quit where the platform allows it) and an outcome screen where the game can be won or lost.
- **FR-007**: In a new game the agent MUST add the applicable baseline by default. In an existing game it MUST propose missing elements before adding them.
- **FR-008**: Every HUD element MUST be driven by real game state.

**Look and restraint**

- **FR-009**: An interface art direction MUST be written before layout, derived from the game's own art direction.
- **FR-010**: Panels, buttons and icons MUST be textured from assets made for the game or supplied by the user, unless a flat look is recorded as the direction.
- **FR-011**: Interface assets MUST be part of the art milestone.
- **FR-012**: The skill MUST NOT offer a default palette, skin or screen layout. Its recipes teach structure and state that their placeholder look has to be replaced.
- **FR-013**: The skill MUST set the five-group limit from User Story 3 and forbid decorative panels without information, permanent titles during play, control hints or instructions on the gameplay screen (temporary ones included), and emoji or font symbols used as icons. On-screen touch controls are controls, not hints. The interaction prompt in FR-005 names the action available on a nearby object and does not explain movement or other controls.

**Response**

- **FR-014**: Buttons MUST have normal, hover, pressed, focused and disabled appearances where the state applies, and sounds for hover and activation.
- **FR-015**: HUD changes for damage, healing, reward and low resources MUST have a visible reaction built with supported features.

**Reliability and checking**

- **FR-016**: The skill MUST include working recipes for a resource bar, an icon counter, a textured panel and button, button sounds, a marker minimap and a timed damage flash. Automated tests MUST show that each recipe loads without diagnostics and that its bound values take effect.
- **FR-017**: The skill MUST state what current UI features cannot do.
- **FR-018**: Before declaring UI work done, the agent MUST capture a gameplay frame with the HUD and review it against the skill's checklist. It uses a reviewer with a fresh context where the host offers one and otherwise labels the result a self-check.

### Key Entities

- **HUD table**: element, reason, visibility rule, state source, feedback, status (delivered, removed by user, not buildable).
- **Interface art direction**: material, shape and edges, color roles, icon style, signature detail.
- **Genre family**: a group of library genres that share a HUD baseline.
- **Recipe**: a minimal working interface fragment with the script that drives it.

## Success Criteria *(mandatory)*

Measured on three fixed briefs (a first-person shooter, a top-down action RPG and a cozy farming game), built with the same agent and model before and after the change. The "before" builds are recorded before any skill is edited.

### Measurable Outcomes

- **SC-001**: In every "after" build all applicable baseline elements are present and react to state with no follow-up prompt.
- **SC-002**: Every "after" build uses its own panel and button textures, and no two share a texture or screen layout.
- **SC-003**: Every "after" build meets the five-group limit or records the reason.
- **SC-004**: Every button in the "after" builds reacts to hover and press with sight and sound.
- **SC-005**: The project owner, comparing screenshots and short play sessions, prefers the "after" build in at least two of the three pairs. This check is manual.

## Assumptions

- This stage changes agent skills, their tests and documentation. It changes no engine or AdaUI behavior.
- Ready interface kits and genre HUD templates are a later stage. So are engine additions: progress bar, font choice, transitions, button sounds in button styles and a rendered minimap.
- Reading the source suggests that bar widths, marker positions and lists can be bound to script values. FR-016 proves this. A recipe that turns out to be impossible returns to design review.
- No third-party UI skill or reference screenshot is copied into the product.
- One model run per brief is a small sample. The comparison shows direction and is not a statistical result.

## AdaEngine Design

- **Contract**: The genre library arrives with its approved design, `Documentation/Designs/agent-genre-skills.md`. This change extends it with interface guidance and updates that design.
- **Ownership**: `Editor/Sources/AdaEditor/Assets/AgentSkills/` (new `ada-game-ui`; edits to `ada-game-builder`, `ada-autonomous-studio` and, where genres need a family, the genre router), `Editor/WebUI/src/skill-presentation.js` with its localization, and `Editor/Tests/AdaEditorTests/`.
- **Alternatives**: A standalone genre table in the new skill would duplicate the library. Bundling a third-party kit now widens the stage and makes games resemble each other. Requiring an image provider would leave hosts without one untextured.
- **Platforms**: Desktop and mobile hosts name their tools differently, so the skill refers to the tools the host advertises. Touch rules follow User Story 4.
- **User documentation**: A new guide `Editor/Documentation/AgentGameUI.md`, linked from the agent catalog and the agent tools guide, with one worked example (from the FR-016 recipes) and the stated limits. Checks: links resolve and the offline documentation catalog is updated by its existing generator.
- **Studio visuals**: No Studio screen changes beyond one more entry in the existing skill list, so no rendered proposal is needed. Interfaces inside games follow their own art direction.
