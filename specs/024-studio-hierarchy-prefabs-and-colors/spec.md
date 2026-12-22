# Feature Specification — Prefab Tabs and Entity Colors in Studio

**Feature Branch**: `main`
**Created**: 2026-12-12
**Status**: Draft
**Input**: Open an embedded prefab scene from Hierarchy and assign colors to entity rows.

## User Scenarios & Testing

### User Story 1 — Open the source of a prefab instance (P1)

As a scene author, I can select the prefab action beside the eye in Hierarchy to edit the linked scene in its own tab and switch back to my current scene.

**Independent Test**: Open a scene with two linked prefab instances and an ordinary entity. Use each prefab action and switch between the source and parent tabs.

1. Given the mannequin playground, when I activate the action on **Player**, Studio opens `Player.ascn` as a scene and keeps the playground tab.
2. Given the same playground, when I activate the action on **Display Mannequin**, Studio opens `PlayerDisplay.ascn`. The action remains available on a hidden instance.
3. Given an already-open prefab, activating the action again focuses its existing tab and preserves edits. Ordinary entity rows only show the visibility action.

### User Story 2 — Mark entities with colors (P2)

As a scene author, I can mark a row with a color and recognize it after reopening the scene.

**Independent Test**: Mark an ordinary entity and a prefab row, undo and redo a change, and save and reopen the scene.

1. Given a row, when I choose a color under **Entity Color**, the marker appears beside its icon and its name stays readable during selection and visibility changes.
2. Given a marked row, choosing **Default** removes the marker. Undo and Redo restore the immediately previous and next choices.
3. Given two copies of a prefab in the same scene, marking one instance root leaves the other copy and the prefab source as they were.

### Edge Cases

- A missing or unreadable source reports an actionable error identifying the scene reference and keeps the current tab active.
- Resolve nested scenes from their owning document within the project assets boundary. If the link resolves to the current document, keep the current tab active.
- Legacy scenes without a color use the existing row style. Unknown color values also render the default appearance.
- Keep the two row actions separately operable at narrow widths. On touch, give each action a distinct 44 × 44 pt hit area and expose the color menu through the existing touch context action.

## Requirements

### Functional Requirements

- **FR-001** Provide a Material Symbols **Open Prefab Scene** button immediately to the left of the visibility button on rows with an authored scene reference. Provide localized help and accessible name, plus hover, pressed and focus feedback on pointer platforms.
- **FR-002** Route opening through the existing scene workspace so canonical paths, active scene switching and tab deduplication follow the usual behavior.
- **FR-003** Present a localized **Entity Color** menu through the hierarchy row's context actions. Offer Default, Red, Orange, Yellow, Green, Blue and Purple with names and a current-choice indicator.
- **FR-004** Render the color as a small marker near the entity icon, retaining normal text, selection, visibility and drag feedback.
- **FR-005** Store the choice as optional editor metadata on the authored scene entity. Scene save/reopen, Undo/Redo and existing collaboration semantics apply to this metadata. The marker has no effect on game rendering or behavior.
- **FR-006** Apply the controls to native Studio surfaces that share the editable scene Hierarchy. Browser workspace changes are outside this improvement.

### Key Entities

- **Scene instance** — An authored entity with a scene resource reference.
- **Entity color** — An optional palette value owned by a scene entity's editor metadata.

## Success Criteria

- **SC-001** A single activation from a prefab row opens or focuses its source scene tab without changing the open parent scene or the entity's visibility.
- **SC-002** A saved color survives closing and reopening a scene and can be set back to Default. Undo and Redo operate in one step per choice.
- **SC-003** The rendered controls work in normal and narrow layouts with English and Russian labels, with keyboard focus on desktop and non-overlapping touch targets on supported mobile layouts.

## Visual Proposal

The annotated desktop image uses the provided Studio screenshot as its base. The row action follows the nearby eye control, with dedicated width and matching optical size. A small marker leaves the entity name at its usual contrast. The example uses the compact hierarchy and row-menu patterns common to focused editors such as Godot. On touch the same actions occupy separate 44 pt targets and the color choices appear in the touch context menu.

![Desktop hierarchy visual proposal](hierarchy-proposal.png)

## User Documentation

Update the hierarchy instructions in `Editor/Documentation/EditorGuide.md` and the guide's generated built-in catalog entry. Use a scene with two differently named instances and an ordinary entity to verify both example flows in Studio. Run the documentation catalog checks and verify that the updated section is reachable from the existing Editor Guide navigation.
