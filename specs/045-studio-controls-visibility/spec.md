# Ada Studio control visibility and keyboard access

- **Work item** `045-studio-controls-visibility`
- **Created** 2026-12-18
- **Status** Draft for design approval
- **Classification** Improvement to the native desktop workspace

## User Scenarios & Testing

### Read the workspace on a high-resolution display (P1)

An author can tell folders from scenes, scripts, and other files at a glance and can enlarge the two tree views independently of the rest of the editor.

1. With Files and Scene Hierarchy open, folder glyphs are filled and use the existing light blue informational accent. Common file types use filled silhouettes and stay recognizable when viewed without color. Existing language logos, entity type cues, and the active row stay recognizable.
2. In **Settings > General > Appearance**, choose **Large** under **Tree size**. Icons, labels, and row hit targets in Files and Scene Hierarchy enlarge immediately. The selected file or entity, expansion, scroll anchor, search/filter, and drag/drop destination remain consistent. Relaunch and switch projects to verify the preference persists.
3. Change **Larger sidebar icons** separately. Both rails respond, while tree sizes and the editing area retain their current sizes. Compare a native 3840 × 2160 display at 100% and 150% display scaling and a narrow desktop window in both languages.

### Find the project, mode, account, and session controls (P1)

1. The project picker beside the mode button has a resting surface and disclosure chevron. Open it with the keyboard, choose a project or dismiss, and observe correct focus and selection.
2. The mode button shows the current mode as **Editor Mode** or **Agent Mode**. Its tooltip names the destination mode. Switching in either direction preserves project and workspace state, including local Agent access while signed out.
3. When signed in to Ada Cloud, the toolbar shows a standalone round avatar with no label, chevron, or resting button background. Its menu opens the existing account screen, AI credits/details, and sharing panel. **Project > Share Session…** opens the same sharing panel with the same state and prerequisites. Opening either entry leaves the current session unchanged.
4. Sign out and see a labeled **Sign in** button in the same toolbar position. Activating it starts the existing Cloud browser authorization flow. Cancelling or failing sign-in returns to a usable editor with the existing Cloud feedback. An unsupported platform displays the existing support/help path with an accurate account state.

### Discover and use keyboard commands (P1)

1. Hover or keyboard-focus a toolbar, panel, tree, scene, or preview control. Its localized tooltip names the exact action and displays its active binding when present. Example **Scale** shows **3** in the focused viewport. Scope or a short usage hint is included when needed.
2. Open the File, Project, or Build menu, or a scoped file/entity/viewport context menu. Scan the labels, meaningful icons, and aligned shortcut column. Key presses and menu selection invoke the same eligible command. A disabled command remains readable and does not execute.
3. With the viewport, source editor, terminal, and Play focused in turn, verify that viewport and tree bindings stay in their applicable contexts. In a text field, a more specific modified chord does not execute a second command or consume unrelated typing.

## Requirements

- **FR-001** The affected desktop controls MUST use larger and optically aligned Material symbols. Target 18 pt glyphs on the main toolbar, both sidebar rails, and inline icon controls in the workspace; increase targets as needed to avoid tight hit areas or clipped glyphs. Preserve existing status and run-control colors, selected states, focus, separators, and accessible names. Keep small decorative chevrons proportionate.
- **FR-002** The Files tree MUST display blue filled open and closed folders and solid file silhouettes where the existing symbol set or matching Material variants support them. Use the existing informational accent for folders and reserved file-type accents for meaningful cases. Ordinary files use readable neutral colors. Preserve established language-logo artwork and scene hierarchy type colors; shape and labels carry meaning alongside color.
- **FR-003** The app-wide **Tree size** preference MUST be independent of rail icon sizing and OS scale. Propose **Standard** (18 pt icons, 13 pt labels, 26 pt typical minimum row) and **Large** (22 pt icons, 16 pt labels, 34 pt typical minimum row). Use shared size metrics for text, glyphs, disclosure affordances, lazy layout, hit testing, drag/drop, and scroll/reveal calculations. The existing **Larger sidebar icons** toggle and stored values remain available, with 18 and 22 pt proposed rail sizes for Off and On.
- **FR-004** The project picker MUST remain in the leading toolbar with a shared control-group surface and border. Keep the current value, disclosure, keyboard behavior, and project switching. The adjacent mode toggle MUST have a readable label and visible button treatment. Provide access to both at narrow widths, using existing panel and overflow behavior where needed.
- **FR-005** The trailing account control MUST consolidate the standalone AI credits and collaboration entry points for authenticated users. Preserve credit status, refresh and details, and the existing sharing panel actions, status, and permissions. Display only the circular avatar at rest, with no rectangular surface, label, or chevron. Keep a localized accessible name, a tooltip, and visible hover and keyboard-focus feedback. Use a neutral circular user glyph where the existing account model has no profile picture. Account identifiers stay private. Keep existing build target, destination, run, animation, and update actions reachable.
- **FR-006** Project > Share Session… MUST route to the existing session panel on supported desktop hosts. Sharing still requires a saved eligible project, the Cloud account, and the relay. The signed-out **Sign in** action uses existing authorization. Provide the existing explanation or remediation when sharing or browser authorization is unavailable. Merely opening a menu or panel never creates, joins, or ends a session.
- **FR-007** Inventory the distinct commands exposed by the affected top toolbar, rails, navigator and hierarchy headers and context menus, scene and preview controls, and menu bar. Preserve existing effective bindings. Assign discoverable, conflict-free defaults to unbound executable commands in that scope, including a keyboard route to mode switching and sharing. Composite controls and data-driven choices use their focused keyboard navigation and activation; give each a localized instruction when a dedicated chord does not apply.
- **FR-008** Tooltips and menu shortcut labels MUST use the binding for the action actually performed, including platform modifier labels and applicable focus context. Where a toolbar action differs from a similarly named menu command, retain its behavior and give it the correct binding and tooltip. Resolve duplicate or overlapping bindings and modifier matching. Preserve system shortcuts and the text editor, terminal, modal, and Play input paths.
- **FR-009** Studio-rendered top-level dropdown menus and affected context menus MUST use readable text (proposed minimum 14 pt) and roomier rows (proposed minimum 30 pt for ordinary commands), with an aligned trailing shortcut column when applicable. Use consistent Material icons selectively for recognizably distinct actions. Preserve grouping, checkmarks, submenu arrows, disabled semantics, keyboard navigation, dismissal, and focus return. Use the native macOS menu bar, with platform typography and native key equivalents; apply the Studio sizing to menus drawn by Studio.
- **FR-010** New labels, tooltips, hints, accessibility names, and states MUST be available in English and Russian. On a constrained window, show the full command name through a keyboard-reachable path, keep essential controls usable, and avoid obscuring focus, viewport, or menu rows. Support UI scaling, visible keyboard focus, reduced motion, and non-color state cues.

## Success Criteria

- **SC-001** At 3840 × 2160 and a narrow desktop width, both languages show distinguishable folder/file/scene/entity icons and readable default and Large tree rows. No clipping, overlap, broken scroll/reveal, or stale drag targets occurs. Verify selection, sizing persistence, existing OS scaling, and rail-size independence.
- **SC-002** One account control exposes the signed-in actions; one signed-out button starts the real existing sign-in flow. The two Share Session entries reach the same panel and reflect the same saved-project, sign-in, relay, and active-session states. Confirm pointer, keyboard, offline, cancellation, and unavailable-platform behavior.
- **SC-003** Every in-scope distinct command in the final inventory has a localized affordance and a working shortcut or focused keyboard route. Verified tooltip, menu, and dispatch values agree. Exercise key scopes, modifier collisions, editable text, terminal, modal, and Play with real input. Check normal, hover, pressed, focus, selected, disabled, open, and error states where applicable.
- **SC-004** Inspect rendered Windows, macOS, and Linux desktop surfaces that receive changes, with screenshot evidence for the 4K and narrow cases. Verify the supported desktop theme, English/Russian rendering, tooltip placement, context-menu labels and shortcuts, and the guide walkthrough.

## Assumptions

- The target is the desktop native AdaUI workbench visible in the supplied Studio screenshot. Browser Playground, iOS, visionOS, and game-authored controls retain their existing layouts and interaction contracts.
- The user-provided Godot screenshots illustrate filled glyph visibility, command hints, and menu scanning. Ada Studio supplies the pane structure, colors, typography, and interaction conventions.
- Desktop account and collaboration support stays within the capabilities of the existing Cloud account and relay services.

## AdaEngine Design

This improvement amends the applicable icon-size, icon-only mode, and trailing toolbar clauses in [Compact desktop workspace](../../Documentation/Designs/studio-compact-workspace.md) and [Desktop toolbar and sidebar icon size](../../Documentation/Designs/studio-toolbar-and-sidebar-icons.md). Preserve their compact pane boundaries, traffic-light placement, selection treatment, and native desktop ownership. Update those designs with the accepted behavior during implementation.

**Ownership.** The top toolbar and workspace mode controls own the visual groups. Appearance settings and the two tree presentations own persisted density and row geometry. Existing Cloud account, credit, and session components supply data and carry out their current actions. Native menu bindings and AdaUI focused shortcut handling remain the source of truth for dispatch. Share command data with Studio-rendered popup rows and the tooltip surface, extending their shared roles where needed. Reuse existing Open Sans and code fonts, Material Symbols, control surfaces, and semantic colors. The bundled Symbols fonts are static; use matching filled glyph assets or variants through the existing icon owner for files and folders.

**Alternatives.** A global zoom would enlarge editing content along with the tree; offer independent tree density to let the author choose. A longer row of separate trailing icon buttons would leave account and collaboration scattered; use an account group and a second sharing entry under Project. Keep a direct mode control with text because switching workspaces is a frequent action. Extend existing menu and keyboard owners so shortcuts do not drift from dispatch.

**Visual proposal.** [Rendered workspace](proposal.png), [menus and signed-out entry](proposal-menus.png), [large tree and shortcut hint](proposal-large.png), and [narrow Russian layout](proposal-narrow.png). The [interactive preview](proposal.html) shows additional hover, focus, account, menu, and settings states. Account content in the preview is illustrative. Design approval covers this visual revision.

### User documentation

Update **Explore and edit** and **Work together** in [Ada Studio guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md), using its existing [DocC Topics entry](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and offline Studio catalog. Explain both size settings, the mode switch, account and sharing entries, qualified shortcut hints, and context menus. Add the tree size note to [Inspector groups and scene hierarchy](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md). Walk through the ViewBuilder example with its folders, AdaScript file, preview and scene, and exercise changing size, locating a shortcut, and opening collaboration on an eligible saved test project. Run the DocC guide checks, regenerate and verify the offline guides, and run localization checks.

