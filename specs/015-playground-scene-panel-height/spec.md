# Feature Specification: Playground Scene Panel Height

**Created**: 2026-12-08

**Status**: Draft

**Input**: Add a small grip to the Scene objects panel in Playground so the user can change its height.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Resize the scene objects panel (Priority: P1)

A creator drags the lower edge of **Scene objects** to give a long list more space or expose more of the game.

**Independent test.** Open a project with a long hierarchy, drag the grip down to show more rows, then drag it up and scroll to the final row.

1. **Given** the expanded scene objects panel, **when** a creator drags the grip down or up with a pointer or finger, **then** the bottom edge follows the gesture within the space reserved for the scene panels.
2. **Given** keyboard focus on the grip, **when** the creator presses Up or Down, **then** the panel changes height and the grip retains visible focus.
3. **Given** a height chosen by the creator, **when** they collapse and reopen the panel or the window shrinks, **then** the panel uses the chosen height within the available space.

### Edge Cases

- A short viewport or a visible Inspector can reduce available height. The heading, search, and grip remain reachable, and the body scrolls when objects exceed the visible area.
- An empty or filtered list retains the grip. Pointer release or cancellation ends the resize. A scene gesture that begins outside the grip follows the existing viewport behavior.

## Requirements *(mandatory)*

- **FR-001**: Playground MUST expose a horizontal resize grip at the bottom of the expanded **Scene objects** panel in Scene and Play. It MUST support mouse, touch and keyboard input.
- **FR-002**: The upper edge and width MUST stay anchored during a resize. The list MUST scroll inside the panel, and the size MUST remain within the applicable layout bounds for the viewport and neighboring Inspector.
- **FR-003**: The chosen height MUST survive collapse and reopen while the workspace is open. It is local UI state within that browser tab's current workspace.
- **FR-004**: The grip MUST have a localized accessible name, a visible focused state, and a touch target at least 44 CSS pixels high on coarse pointers.

## Success Criteria *(mandatory)*

- **SC-001**: In a rendered desktop browser, the grip changes the height in both directions. The top of the panel remains stationary, and a long list can scroll to its last item.
- **SC-002**: A narrow touch viewport can resize the panel with a finger. Keyboard users can resize it in both directions at normal and increased text scale. English and Russian retain a readable layout.
- **SC-003**: Collapse and reopen retain the chosen height. A short viewport and a selected object's Inspector both leave the grip and list usable.

## AdaEngine Design

The existing Playground workspace owns the height. Keep the current floating panel, title, search, list and Inspector layout. Place a short centered grip at the lower edge in the existing Studio colors. The visual treatment follows the compact resize divider in the Studio workspace. Use the existing responsive scene sidebar for bounds and allow the list to take up the available space. This improvement applies to the browser workspace and uses its current localization catalogs.

[Rendered visual proposal](proposal.png) shows the default grip in context. The proposed gesture stretches the panel down from that edge. The current content-sized layout serves as the initial height until the user resizes.

## User Documentation

Update [Ada Studio Web](../../Editor/Documentation/StudioWeb.md) near the scene controls, reachable from the Editor Guide's existing Ada Studio Web link. Demonstrate opening a scene, dragging the grip, scrolling a reduced list, and resizing with Up and Down. Verify the example with the rendered browser fixture, the WebUI tests and localization checks, and regenerate and verify the offline guide snapshot.
