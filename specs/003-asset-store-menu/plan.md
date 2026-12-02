# Implementation plan — Ada Asset Store tab

The Windows and macOS project menu opens a single, transient marketplace tab in the main editor group. The approved [specification](spec.md) and [visual proposal](asset-store-menu-preview.png) define the interaction.

## Technical context

- Route the menu through the project window's existing `EditorMenuCommandRouter`. Store the open tab, its lightweight browse state, and its selection in that window's `EditorWorkbenchViewModel`.
- Integrate document selection and focus with the existing pane model. Use the same tab chrome, button style, Material close icon, and localization as the rest of the desktop workbench.
- Keep the gallery's browse fields with the open tab across remounts. Leave transient requests and preview cleanup with the existing gallery lifecycle. Use the standard tab-close command when the Store's group has focus.
- The Editor package uses Swift 6.2 language mode and Swift Testing. Its relevant platforms are Windows and macOS. The interaction does not require the live catalog to succeed before the tab opens.

## Constitution check

The design hash has explicit approval. Production changes have exact scope, a focused regression test, and a discoverable guide update. Shared editor chrome and window routing retain their ownership. Rendered review covers both native desktop platforms where available, with unavailable platform evidence recorded separately.

## Evidence and documentation

- Verify the production menu action, singleton tab, release of the tab on close, and both active and inactive close paths. Reuse an existing workbench UI test harness and isolated project fixtures.
- Update the existing marketplace design, `Editor/Documentation/EditorGuide.md`, and its bundled offline catalog. `Editor/Documentation/StudioTools.md` and `Editor/README.md` link to the walkthrough. Check bilingual localization and offline documentation generation.
- Exercise the walkthrough in [quickstart.md](quickstart.md) in both languages on the supported desktop platforms, then run the Ada validation and independent review.
