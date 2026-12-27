# Studio launcher ignores the editor theme

- **Slug**: studio-launcher-theme
- **Created**: 2026-12-27
- **Source**: user report and four Windows screenshots
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract

## Report and reproduction

The start window looks markedly different from the rest of Ada Studio. Open the
desktop launcher at 1024 × 700 logical points. Visit Projects and start creating
a project, then visit Templates, then Samples while loading and after selection.
Compare the same window with the workspace tool strip, navigator and Inspector.

The screenshots show oversized glass controls, faint labels, dark session text on
a dark background, a clipped Templates tooltip, doubled version control button
surfaces, a partly hidden Lore introduction and a violet sample action. This
violates the [Studio rules](../../../AGENTS.md#ada-studio-visual-design-rules) and
[native control requirements](../../../Editor/Documentation/Design/Controls.md).
The [compact workspace](../../../Documentation/Designs/studio-compact-workspace.md)
already defines the requested appearance.

## Code paths and diagnosis

High confidence. In `Editor/Sources/AdaEditor/UI`, `ProjectOpeningView.swift`
uses the game palette, launcher-only glass styles, a floating action overlay and
a tooltip constrained to its button. `ProjectOpeningRecentProjectRow.swift`,
`ProjectOpeningRenameDialog.swift` and `EditorExamplesView.swift` repeat the
palette and sizes. The launcher applies the editor theme to isolated children.
The project type field already uses the shared dropdown. Three landing footer
commands only change an invisible status string.

## Proposed remediation

Restore the existing native Studio treatment on these surfaces. Retain the
three columns, section order, centered landing, minimum window, menu and title
bar behavior, conditional commands, recent-project actions and project workflows.
Keep the separate browser and phone launchers unchanged.

- Use the editor theme, compact rail, full-width selection, matching headers,
  framed searches, readable path and status text and a dedicated place for
  session, update and credit actions. Keep full labels available on focus.
- Use the existing field, dropdown and toggle mechanisms. Keep one selected
  treatment per choice, visible disabled states and a fixed action footer.
  Keep Lore help accessible without overlapping the form. Preserve the touch
  navigation title, safe areas and touch targets on shared layouts.
- Use the same control styles in Templates, example loading, results, errors,
  project details and rename. Connect the existing footer labels to Studio's
  documentation and the project's issues, discussions and repository destinations.
  Translate launcher text through both `Assets/Localization` catalogs and keep
  user names, paths and catalog data verbatim.

Use the existing editor fonts, icons and logo. The compact spacing lets authors
scan the list and reach the last field. Reserve blue for interaction and
selection, plus the workspace folder glyphs. Neutral secondary text separates
paths and tags from names. Use only state feedback for motion. No new theme,
navigation, service, persistent setting or bulk removal action is required.

## Tests and risks

Exercise the mounted AdaUI launcher in `Editor/Tests/AdaEditorTests`. Check
search and action bounds, aligned headers, available form space, keyboard and
pointer activation, selection, example states and the existing iPad layout.
Keep the existing project store, packaging, diagnostics, Lore, catalog and
localization coverage. Inspect the staged Windows build at minimum and larger
sizes in English and Russian. Check tooltips, caret, dropdown, disabled and
busy feedback, unavailable rows and error recovery. Account for the native
caption and longer translations. Record unavailable host checks separately.
Avoid changes to project data, file handling, the editor-wide palette or the
behavior of other windows.
