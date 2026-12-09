# Feature Specification: Studio Tweaks Panel

**Feature Branch**: `017-studio-tweaks-panel`

**Created**: 2026-12-08

**Status**: Draft

**Input**: User description: "Like the tweak feature in Unity Spark: ask the agent for a quick control path, for example to adjust lighting across the whole scene, and be able to keep fine-tuning it. We have A2UI, but its cards live in chat history instead of a persistent tab."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Keep fine-tuning from a persistent tab (Priority: P1)

A creator opens the **Tweaks** tab in Ada Studio and drags a slider such as "Torch brightness". All matching objects change in the viewport while dragging. The tab and its groups are still there after switching chats, restarting Studio, or cloning the project on another machine, and they work without a connected agent.

**Why this priority**: This is the missing value. A hand-written tweak file already makes it usable.

**Independent Test**: Add a tweak file to a project with several point lights, open the scene, drag the slider, restart Studio, and drag it again with no agent configured.

**Acceptance Scenarios**:

1. **Given** a tweak bound to point lights named `Torch*`, **When** the creator drags its brightness slider, **Then** every matching light updates in the viewport during the drag.
2. **Given** a completed drag, **When** the creator presses Undo once, **Then** every affected light returns to its value from before the drag.
3. **Given** a tweaked value, **When** the creator changes one matching light in the Inspector, **Then** the tweak shows that the values differ, and the next drag sets them all to one value.
4. **Given** a project with tweak files and no configured agent, **When** Studio opens the project, **Then** the controls are fully usable.

### User Story 2 - Ask the agent to build or extend a tweak (Priority: P2)

A creator writes "give me a quick way to adjust all the torch light in this cave". The agent inspects the scene, saves a tweak group, and says what it controls. The creator later asks it to add reach and colour to the same group.

**Why this priority**: It removes hand authoring and is the experience the request names.

**Independent Test**: From an empty Tweaks tab, make that request in Agent Chat and operate the resulting controls.

**Acceptance Scenarios**:

1. **Given** an open scene with torches, **When** the agent saves a tweak group, **Then** it appears in the Tweaks tab without a restart and states how many objects it affects.
2. **Given** a request naming a missing field or matching no objects, **When** the agent saves the tweak, **Then** Studio rejects it with a reason the agent can act on, and writes nothing.
3. **Given** an existing group, **When** the agent adds a control, **Then** the other controls and the current scene values are unchanged.
4. **Given** the creator is chatting, **When** a tweak is saved, **Then** the chat stays in place and the Tweaks tool icon shows that something new is available.

### User Story 3 - Tune gameplay parameters of scripts (Priority: P3)

A creator tunes an exported value of an AdaScript object, such as a slide cooldown, from the same tab.

**Why this priority**: It extends the tab from look to game feel using values already stored in scenes.

**Independent Test**: Bind a tweak to an exported script field, change it, start Play, and observe the new behaviour.

**Acceptance Scenarios**:

1. **Given** an exported numeric field on an object in the scene, **When** the creator changes its tweak and starts Play, **Then** the game uses the new value.
2. **Given** a value written as a constant in script code, **When** the creator asks to tweak it, **Then** the agent proposes exporting it as a script change the creator can review, then binds to the exported field.

### Edge Cases

- No object matches, or the component or field no longer exists: the control is disabled, names what is missing, and offers **Fix with agent** and **Remove**. Other controls keep working.
- The tweak file cannot be read or uses a newer format version: its group shows the file name and the problem, and Studio leaves the file unchanged.
- The group's scene is not the open scene: the group is collapsed and offers **Open Scene**.
- A scene value is outside the control's range: the numeric field shows the real value, the slider handle rests at the nearest end, and nothing is written until the creator interacts.
- Play is running: edits go to the authored scene and a notice says they apply after Play restarts.
- An agent turn is running: the tweaks stay usable, and the agent sees a changed scene revision as it does after any manual edit.
- A matching object is added or removed later: a name or component match follows it; an explicit object list does not grow.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Desktop Studio MUST offer a **Tweaks** tool in the right tool strip, beside Inspector and Agent Chat.
- **FR-002**: Tweak groups MUST be stored as text files in the project under `Tweaks/`, suitable for version control and independent of chat sessions, agent identity and machine.
- **FR-003**: A tweak file MUST hold only presentation and bindings. Current values MUST be read from the scene, so external edits appear in the tab.
- **FR-004**: Controls MUST support: number (slider with numeric entry, range, step and optional unit), toggle, colour, and choice from a list.
- **FR-005**: A binding MUST name one scene, a component field or an exported AdaScript object field, and its targets: explicit objects, a name pattern, or every object with that component.
- **FR-006**: Each group MUST show what it affects and how many objects match, and MUST let the creator select those objects in the scene.
- **FR-007**: Changing a control MUST update all its targets without any agent request. Fields that the viewport can update in place MUST preview during a drag; other fields MUST apply on release.
- **FR-008**: One drag, typed entry, toggle, choice or confirmed colour MUST create exactly one Undo step in the scene's normal history and follow normal scene saving.
- **FR-009**: Differing target values MUST be shown as such and MUST NOT be overwritten until the creator interacts.
- **FR-010**: A colour control MUST work with colour fields and with local-light radiance. For radiance above 1 it MUST change the hue while keeping the current peak value.
- **FR-011**: The agent MUST be able to list, create, update and remove tweak groups through a dedicated tool that validates bindings against the project and follows the agent's existing permission and plan-mode rules.
- **FR-012**: Studio MUST validate every tweak file on load, including files edited by hand. Files contain data only: no scripts, commands or paths outside the project. A project is limited to 64 groups, 32 controls per group and 1,000 targets per control, and exceeding a limit is reported.
- **FR-013**: The tab MUST provide empty, mixed, broken, other-scene, Play-running and file-error states, and **Ask the agent** opens Agent Chat with an editable, unsent request.
- **FR-014**: The creator MUST be able to remove a group from the tab after confirmation. Removing a group MUST NOT change scene values.
- **FR-015**: Studio interface text MUST be available in English and Russian. Titles and labels written in tweak files are shown as written. Every control MUST be reachable by keyboard and have an accessible name.

### Key Entities

- **Tweak group**: A titled set of controls for one scene, stored in one file.
- **Control**: A label, kind, range or options, and one binding.
- **Binding**: The targets and the field they share.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A creator reaches an existing control and changes the scene in two actions or fewer, in any chat or after a restart.
- **SC-002**: With 100 matching lights, the viewport reflects a slider drag within 100 ms on the validation machine.
- **SC-003**: 100% of interactions are reverted by exactly one Undo.
- **SC-004**: A tweak group created on one machine works on a fresh clone without extra setup.
- **SC-005**: No tweak interaction sends a model request.

## Assumptions

- First delivery covers the AdaUI desktop editor on macOS, Windows and Linux. Web, iPhone, iPad and visionOS Studio do not show the tab and leave tweak files untouched.
- The tab is part of the Editor interface. The Agent interface does not gain a Tweaks view in this delivery.
- Objects inside nested scene instances are not targets.
- Tweak files are authoring data and are not needed by exported games.

## Out of Scope

- Changing values inside a running Play world. This is the planned second stage.
- Editing constants in source code from a control.
- Relative "multiply" controls, presets, pinning, manual reordering, vector, text and asset controls.
- Changes to existing A2UI chat cards.

## AdaEngine Design

### Current contract and change

A2UI chat cards (`Editor/Documentation/A2UI.md`) can apply scene changes locally, but only from a button, inside a chat session, and guarded by a whole-document revision that any other edit invalidates. Their controls are not bound to scene fields. That contract stays unchanged. Tweaks adds a separate project-owned surface that writes single fields into the open scene document through the same history and autosave path as the Inspector.

### Ownership

The editor package (`Editor/Sources/AdaEditor`) owns the file format, validation, tool, tab and agent tool. The tab reuses Studio's numeric field, colour field, dropdown, slider and toggle. The runtime engine gains no dependency on tweaks.

### File format (version 1)

One group per `Tweaks/<name>.tweak` file, YAML like scene documents. Component and script identifiers are the ones scene documents store.

```yaml
version: 1
title: Torches
scene: Assets/Scenes/Cave.ascn
controls:
  - id: brightness
    label: Brightness
    kind: number
    min: 0
    max: 8
    step: 0.1
    targets: { name: "Torch*" }
    component: PointLightComponent   # shortened here; the stored form is the scene's type identifier
    field: intensity
  - id: cooldown
    label: Cooldown
    kind: number
    min: 0
    max: 20
    unit: s
    targets: { ids: ["player"] }
    script: SlideController
    field: cooldown
```

### Alternatives

- **Pin chat cards into a tab**: rejected. They have no live binding or read-back, go stale after any edit and are tied to a chat session and agent.
- **Project Studio Tools extension**: rejected for this delivery. Its scene API cannot read or write component fields and its values are not stored.

### Visual proposal

[mockup.html](mockup.html), revision 1: tab layout, control states, and empty, mixed, broken, other-scene, Play and file-error states in the Studio dark theme. Approval of this spec approves that revision.

### User documentation

A new guide `Editor/Documentation/Tweaks.md` with the torch example, linked from `Editor/Documentation/EditorGuide.md` and included in offline documentation. A bundled agent skill describes the tool and format, and the agent interface reference lists the capability and its limits. Checks: the offline documentation update, link validation, and loading the guide's example as a test fixture.

### Verification

Swift Testing covers format validation and limits, target matching, mixed values, one Undo step per interaction, colour conversion, broken bindings and the agent tool. Rendered verification covers every listed state, keyboard use, narrow width and both languages. Platforms that were not launched are reported as unverified.
