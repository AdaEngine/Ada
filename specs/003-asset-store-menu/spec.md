# Feature Specification — Ada Asset Store tab

**Created** 2026-12-02
**Status** Draft

## User Scenarios & Testing

### User Story 1 — Open the Store when needed (Priority P1)

A desktop Studio user opens the marketplace from the project menu and switches between the Store and project files while browsing.

1. Given a newly opened or reopened project, the workbench starts with zero Store tabs.
2. Given an active project, selecting **Project → Ada Asset Store** opens and selects one Store tab in the main editor group, even when that group has no open files.
3. Given an open Store tab, selecting a file leaves the Store tab available. Selecting the Store tab or using the menu command again focuses the same tab and preserves its current search and selection.

### User Story 2 — Close the Store after browsing (Priority P1)

A desktop Studio user closes the Store from its tab and resumes editing.

1. Given the selected Store tab, clicking its close button or using **Close Editor Tab** closes the Store and returns to the previously selected document in that group, or the normal empty workbench if that document is unavailable and the group has no files.
2. Given an inactive Store tab and an active document, clicking the Store's close button keeps the document selected.
3. Given a closed Store tab, selecting the menu item opens a new Store tab and restores access to the catalog.

### Edge Cases

- With a split workbench, the Store belongs to the main group. Opening it focuses that group, and closing an inactive Store respects the document and group already in focus.
- When the previous document has closed and the main group still has documents, closing the Store uses the group's current document selection or its normal document fallback.
- Rapidly invoking the menu command still leaves a single Store tab in the active project window. Each project window manages its own tab.

## Requirements

### Functional Requirements

- **FR-001.** Open the built-in Store only from **Project → Ada Asset Store** in a project window on Windows and macOS. Add the item below the existing separator and above **Project Settings**. Use the existing Russian localization for both menu labels.
- **FR-002.** Keep one independently selectable Store tab per project window until it is explicitly closed. Reopening the project starts with the Store closed.
- **FR-003.** Use the regular workbench tab appearance and close affordance. The close button must have a localized accessible name, a tooltip, visible focus, and the same hover and pressed feedback as neighboring tab buttons.
- **FR-004.** Route the standard **Close Editor Tab** command to the selected Store when its group has focus. Closing the Store follows the selection behavior described in User Story 2.
- **FR-005.** The Store tab exposes the existing browsing, preview, ZIP download and plugin installation flow. Keep the External Asset Library available through its existing Studio Tools entry points.

## Success Criteria

### Measurable Outcomes

- **SC-001.** A start → open → switch to file → open again → close → reopen project walkthrough produces Store tab counts of 0, 1, 1, 1, 0, and 0 respectively.
- **SC-002.** Mouse and keyboard walkthroughs close the selected Store without closing the existing file. Closing a background Store leaves the current document and group active.
- **SC-003.** On Windows and macOS, the menu item and selected and inactive tab states are readable in English and Russian. On the supported narrow layout, users can reach the tab and close button through the existing tab bar scrolling.

## Assumptions

- The screenshot of the **Project** menu identifies the intended location in the top menu bar.
- The scope is the built-in marketplace on the two desktop platforms where its workbench tab is currently available. The catalog and Studio Tools keep their existing ownership.

## AdaEngine Design

This design changes the Ada Asset Store entry point and tab lifecycle in the [marketplace design](../../Documentation/Designs/studio-marketplace-integration.md). The desktop menu and project workbench own the interaction. The editor guide describes how users open and close the marketplace.

The [Windows visual proposal](asset-store-menu-preview.png) applies the existing Studio menu and tab chrome to the screenshot's layout. The menu state shows the tab bar before the Store is opened. The second state shows the selected Store and its hovered close button. The macOS application menu bar uses the same item placement within **Project**.

Update the durable marketplace design and the [Asset Store walkthrough](../../Editor/Documentation/EditorGuide.md#asset-store), reachable from Studio Help and the Editor Guide contents. Refresh the bundled documentation catalog and check it with `python Editor/scripts/update-offline-documentation.py --check`. Verify the documented open and close sequence on Windows and macOS, using a temporary project and the standard menu and tab controls. Also verify the selected, background, hover and keyboard-focus states, split and narrow workbenches, and both supported languages.
