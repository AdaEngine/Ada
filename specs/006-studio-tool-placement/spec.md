# Studio Tool entry placement

**Status** Draft for approval

**Created** 2026-12-04

## User scenarios and testing

- An enabled inspection tool declares `panel.left`. Its own icon appears on the left tool strip. Clicking it opens the tool in the left pane. Clicking it again collapses that pane. A tool declaring `panel.right` gets the equivalent behavior on the right.
- A tool declaring `workspace` gets an icon near the editor tabs. Opening it focuses a dedicated tool tab. Reopening it focuses the same tab. Closing it returns focus to the previous workbench tab or its launcher.
- An animation extension declares `menuBar` with a 3D model target. With a supported model open in Animator, the user selects **Plugins → Kimodo** from the top menu bar. The command carries Kimodo's icon and opens its panel for the active model. Generation still starts from the panel's Generate button.

## Requirements

- **FR-001** A tool may declare one primary `placement` from `panel.left`, `panel.right`, `workspace`, and `menuBar`, plus an optional `icon` from Studio's bundled Material Symbols. Use the existing tool icon as the fallback. A tool may declare an optional `context` of `asset.model3D` to require an active 3D model. Installation, enablement and revocation remain in Studio Tools settings.
- **FR-002** A project AdaScript tool may declare these values in `@tool`. A signed desktop extension may declare the same values in its signed manifest. A tool may select an existing contributed panel as its primary destination when it has several. Entries without placement metadata use their existing Studio Tools route, including existing workbench plugins and previously installed signed packages. An invalid placement or unsupported context reports a declaration error. An absent or unavailable symbol falls back to the shared icon.
- **FR-003** Studio displays the primary launcher on its declared surface with its localized name, standard tooltip, keyboard focus, and selected state where applicable. `menuBar` entries appear with icons and labels under a top-level **Plugins** menu between **Window** and **Help** in the project workspace. Show an empty state when no enabled tool uses this placement. Show the commands of enabled tools whose context does not match as disabled. Activation revalidates the project, permissions and active target before opening the tool. A stale command cannot open a tool in a different project or start a job. Asset and hierarchy context menus and desktop file managers are outside this scope.
- **FR-004** Only enabled tools for the current project appear on these surfaces. Project switch, disable, uninstall, and failed or replaced activation retire launchers and close or detach their panels. Reopening an enabled tool restores its current session where the existing host supports it. A launcher conveys no new project, filesystem or worker permissions.
- **FR-005** Deliver the new placements first in the native Windows and macOS Studio shells. Existing tool entry behavior remains available on other surfaces supported by the respective tool. The external Kimodo package declares `menuBar` for `asset.model3D`, with the Studio animation icon. This does not require changes to the generation or clip format.

## Success criteria

- **SC-001** On Windows and macOS, register one fixture for each of the four placements. Verify that only its declared launcher appears, panel location persists across pointer exit, a workspace tab is reused after repeated activation, and a legacy tool without the new fields opens as before.
- **SC-002** Open a supported 3D asset and use **Plugins → Kimodo**. Verify that the panel shows the active model and opening it starts no generation. Switch to a second asset and verify that the command opens for that model. On a non-model tab, verify that Kimodo is disabled. Verify that disabling the plugin removes its command, an empty menu is readable, and the neighboring top-level menus remain accessible.
- **SC-003** Inspect the rendered launchers, focus, selected and open states, and a long localized tool name at narrow and normal widths in English and Russian. Exercise keyboard access and verify that overflow uses the existing surface overflow behavior.

## AdaEngine design

Studio Tools currently hosts AdaScript panels registered with `addPanel(location: "right")`, separately declared workbench documents, and signed desktop animation extensions listed in the Studio Tools sidebar. Keep their existing panel and permission hosts. A shared editor-side contribution list resolves enabled tool entries and routes them into the existing left and right rails, workbench tabs, or the main menu's top-level **Plugins** menu. Extend `EditorMenuBar` with the workspace commands through the existing `UIMenu` and `MenuItem` presentation on desktop. The AdaScript registration continues to identify the contributed `.ui` resource. Its new placement metadata selects where that UI opens. A main menu action opens the existing panel host for the active target through its stable identity. An icon identifies a built-in Material Symbol by name. Its declaration carries no executable logic.

The [rendered proposal](studio-tool-placement.png) shows four alternatives in the existing desktop theme. The Kimodo example uses the main menu bar from the supplied screenshot. The existing Studio Tools list continues to provide access to consent and extension management.

Update [Studio Tools](../../Editor/Documentation/StudioTools.md) and its [Editor Guide](../../Editor/Documentation/EditorGuide.md) entry with the placement fields and runnable examples. Update [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md) and the external Kimodo README for opening from **Plugins** in the top menu bar. Verify the examples in the desktop host and verify offline guide navigation.
