# Feature Specification: Playground Mobile Project Menu

**Created**: 2026-12-08

**Status**: Draft

**Input**: Move the left project navigation rail into a top hamburger menu on small browser screens.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Navigate a project with the full viewport width (Priority: P1)

On a phone, the creator opens the menu at the top left to navigate from the game to scenes, assets or code. When the menu closes, they see the full-width workspace again.

**Independent test.** Open a project at 390 CSS pixels, open the top menu, choose Assets, reopen it, and navigate back to Scene. Check that the selected section and editor state are preserved and that the rail does not occupy a column.

1. **Given** a project open on a compact screen, **when** the menu is closed, **then** the left rail is replaced by one top-left button and its column is available to the workspace.
2. **Given** the menu button, **when** a creator opens it by touch, mouse, or keyboard, **then** the current navigation actions are available with text labels and visible focus.
3. **Given** an open menu, **when** a creator presses Escape, clicks outside, chooses an entry, or resizes to desktop width, **then** the menu closes. Escape returns focus to the trigger.

### Edge Cases

- A long project name and expanded Russian text may truncate the breadcrumb. The menu trigger and project actions remain reachable.
- Short windows scroll the list within the menu. The opened menu stays above the isolated running scene.
- The existing project workflow handles unavailable actions, repository-specific restrictions, and any confirmation triggered by navigation.

## Requirements *(mandatory)*

- **FR-001**: Within the existing compact project breakpoint, Playground MUST place project navigation in a top-left disclosure button and release the rail column in Scene, Play, Assets, Code, and other open project sections.
- **FR-002**: The menu MUST reuse the navigation actions the project already offers, including Playground home, Overview, Scene, Assets, Code, Assistant where available, and Agent settings.
- **FR-003**: The compact trigger and rows MUST provide 44 CSS pixel touch targets, localized labels, visible keyboard focus and the current section's selected state where applicable.
- **FR-004**: The existing desktop project rail and library navigation MUST retain their entry points.

## Success Criteria *(mandatory)*

- **SC-001**: At compact widths, a creator can navigate among Scene, Assets and Code using the menu and recover the same project state.
- **SC-002**: At 390 CSS pixels, mobile Play shows the centered viewport toolbar in the available width. The menu opens, scrolls where needed, supports focus and dismissal, and fits English and Russian labels.
- **SC-003**: Switching to a wide viewport restores the project rail and clears the open compact menu. The repository action is still reachable at the opposite end of the compact toolbar.

## AdaEngine Design

Use Playground's existing header, navigation actions and control surfaces. Place the disclosure at the beginning of the breadcrumb row. Its visible three-line icon uses the existing Studio stroke weight. The panel opens under the control and lists the project destinations with their current icons and text labels. Run, Annotate and repository actions remain part of the header. Restrict the compact layout to open project views within the existing compact project breakpoint.

[Closed menu proposal](proposal-closed.png) and [open menu proposal](proposal-open.png) show the control and released workspace width in the Russian browser interface.

## User Documentation

Update [Ada Studio Web](../../Editor/Documentation/StudioWeb.md), reachable from [Editor Guide](../../Editor/Documentation/EditorGuide.md). Demonstrate how to open the mobile menu and switch between Scene, Assets and Code. Verify the flow in a rendered compact browser, run WebUI and localization checks, and regenerate and verify offline documentation.
