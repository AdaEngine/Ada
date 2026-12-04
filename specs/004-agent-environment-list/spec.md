# Feature Specification: Agent Argument and Environment Lists

**Feature Branch**: `004-agent-environment-list` (work item ID)

**Created**: 2026-12-02

**Status**: Draft

**Input**: Replace the single-text argument and environment editors in Ada Studio's ACP connection settings with editable lists that support adding and removing individual items.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add a variable (Priority: P1)

A Studio user configuring a local agent adds a variable from the ACP Connection page.

**Why this priority**: Adding a variable is the immediate reason to open the editor.

**Independent Test**: Open the ACP Connection page with a saved variable, add `CODEX_PATH` with a local executable path, save, and reopen settings.

**Acceptance Scenarios**:

1. **Given** a saved variable, **when** the user chooses **Add Variable**, **then** a blank editable Name and Value row appears and the Name field receives focus.
2. **Given** a valid new row, **when** the user selects **Save Agent Settings**, **then** both variables appear on reopen and are passed to the next agent process launched with those settings.

### User Story 2 - Add, edit or remove a launch argument (Priority: P1)

A Studio user configures the agent's launch arguments one at a time in the order the process will receive them.

**Why this priority**: Paths and other values can contain commas or spaces. A row provides a clear boundary for each argument.

**Independent Test**: Open settings with two stored arguments, edit one, add a path containing a space and comma, remove the other, and save. Reopen settings and inspect the next launch.

**Acceptance Scenarios**:

1. **Given** a saved argument list, **when** the user chooses **Add Argument**, **then** a blank editable row appears at the end and receives focus.
2. **Given** an edited argument and an added path containing a space and comma, **when** the user saves, **then** both reach the next process as separate arguments in the displayed order, with their contents preserved.
3. **Given** two separate rows with identical text, **when** the user removes one row and saves, **then** the other row remains and the relative order of the surviving arguments is preserved.

### User Story 3 - Edit or remove an existing variable (Priority: P2)

A Studio user can correct a path or remove an override directly in the list.

**Why this priority**: Each setting can be changed independently as agent configuration evolves.

**Independent Test**: Load settings containing two variables, change the name or value of one, remove the other, save, and inspect the next launch.

**Acceptance Scenarios**:

1. **Given** multiple rows, **when** the user edits one and removes another, **then** the draft shows those changes immediately and saved settings change together when the user saves.
2. **Given** the last row, **when** the user removes it and saves, **then** the empty state appears with **Add Variable** available and no custom variables are sent on the next launch.

### User Story 4 - Correct an invalid entry (Priority: P3)

A Studio user can find and fix an incomplete or conflicting name after trying to save.

**Why this priority**: An accidental duplicate or unfinished row should not silently overwrite a saved setting.

**Independent Test**: Add a blank row, then try a name already in the list. Verify both errors and correct the draft for a successful save.

**Acceptance Scenarios**:

1. **Given** a blank, invalid, or duplicate name, **when** the user tries to save, **then** the affected Name field shows an actionable error, focus moves to the first invalid field, and the draft and previously saved settings are preserved.

### Edge Cases

- An empty list is valid. An added row with an empty name must be completed or removed before saving.
- Empty values are valid. Commas, equals signs, quotation marks, Unicode and surrounding spaces in a value survive saving and reopening, including values such as executable paths with spaces.
- An argument row may contain an empty string, which is passed as one empty argument. An empty list launches with zero custom arguments. Repeated arguments are valid.
- Long arguments, names and values remain editable in narrow settings windows. Deleting a row keeps the other rows' drafts and leaves focus on the next available control in the same list, falling back to its Add button.
- Existing persistence errors and the active-agent save restriction continue to use the settings feedback path. The current draft remains available for retry.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** The ACP Connection page MUST show each configured variable as one editable Name and Value row, with a labeled **Add Variable** action and a remove button per row.
- **FR-002** Add MUST append a row and focus its Name field. Remove MUST affect only the targeted row. Both actions MUST change the draft until **Save Agent Settings** is used.
- **FR-003** Studio MUST reopen the existing saved settings in the list and save updated settings in the existing format. Agent launches MUST continue to receive custom values under the current launch rules.
- **FR-004** Save MUST trim surrounding whitespace from new and edited names and preserve existing spellings for untouched names. Save MUST reject an empty name, a name containing an equals sign, line break or null character, or a duplicate resulting name. Existing platform-specific rules govern key casing at launch.
- **FR-005** Values MUST preserve the user's text exactly. Save MUST report a value containing a null character rather than passing it to a process. Errors MUST retain entered text and identify the affected field.
- **FR-006** The controls MUST use the Studio theme, visible labels and focus, and English and Russian copy. Each remove button MUST expose a localized tooltip and accessible name. Both lists MUST support keyboard operation, narrow layouts and text scaling using the settings page's scrolling area.
- **FR-007** The ACP Connection page MUST show each existing argument as a single editable row in stored order, with a labeled **Add Argument** button and a remove button per row. Add MUST append and focus the new row. Remove MUST affect only the targeted row. Both actions MUST change the draft until **Save Agent Settings** is used.
- **FR-008** Studio MUST save and pass each argument as one string in the displayed order. Commas, spaces, quotes, equal signs, Unicode, duplicate strings and empty strings MUST survive a save and reload. Save MUST report a null character beside the affected argument, retaining the draft and previously saved settings.
- **FR-009** **Save Agent Settings** MUST save both lists together once all rows are valid, including edits made to both lists in the same draft.

### Key Entities *(include if feature involves data)*

- **Environment variable** represents a process variable name and its text value.
- **Launch argument** represents one exact string passed to the agent process, with a position in the argument list.
- **Connection draft** includes pending additions, edits and removals in both lists until the user saves.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** A user can add a variable with one **Add Variable** action, fill two fields, and save once. A pre-existing variable and the added variable both reach the next agent launch.
- **SC-002** Removing a single row takes one remove action and one save. The removed key is absent from the saved custom variables and all other entries keep their values.
- **SC-003** An older settings file with multiple variables reopens with all entries. A save round trip preserves examples with an empty value, a comma and equals sign, Unicode and a path containing spaces.
- **SC-004** At normal and narrow sizes, every field and action is reachable by keyboard. English and Russian layouts show the empty state, focused entry and validation error without collisions.
- **SC-005** Saving a list with a flag, a path containing a space and comma, an empty argument and a repeated argument preserves the number, order and contents of those entries through reload and the next launched process.

## Assumptions

- Both lists belong to the existing shared native ACP Connection page. The Windows and macOS desktop ACP paths are primary verification targets. Browser and mobile agent settings use separate flows.
- The environment list initially displays saved names in sorted order. The argument list follows saved launch order. New draft rows appear at the end of their respective list and keep their position while edited.
- Values remain readable and editable as they are today. Storage, agent selection, authentication and the timing of process launches retain the existing contract.

## AdaEngine Design

- The shared AdaEditor settings view owns labeled rows and actions. The app-wide agent settings draft owns pending edits. The existing connection settings save path owns validation, persistence and handoff to later agent launches. The stored argument array and environment map need no format migration.
- Use inline rows and the existing Save action. The neighboring Skill folders control informs the layout. The proposal follows IntelliJ IDEA's compact settings density within Studio's existing theme.
- [Rendered visual proposal](environment-proposal.png) shows both lists in an English desktop draft, a Russian narrow validation state and the two empty states. This is the draft for human approval. Keep the existing footer and use an inline error with room for localized text.
- Update the user-facing [Agent catalog](../../Editor/Documentation/AgentCatalog.md) with an **ACP connection arguments and environment** section, linked from its setup introduction and the [agent tools guide index](../../Editor/Documentation/AgentGuides/agent-tools.md). Explain adding, editing, removing and saving `CODEX_PATH` and passing a path with spaces as a single argument. Verify the examples with a local executable or test agent, check guide links, and run the offline documentation freshness check for any affected bundled guide.
- Verify saved data and agent launch behavior with a settings round trip and a controlled local ACP process that captures the arguments and environment it receives. Inspect both released lists in actual native settings at normal and narrow sizes with English and Russian, then exercise empty, populated, hover, pressed, keyboard focus and validation states.
