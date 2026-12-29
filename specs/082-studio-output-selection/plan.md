# Implementation Plan — Select and Copy Studio Diagnostics

## Summary

Enable AdaUI read-only text selection for the virtualized rows of the desktop Problems and Build Output panels. Add a localized Copy All control to each panel that copies the underlying model's complete list of rows in display order.

## Technical Context

- Swift 6.2 language mode and native AdaUI on Windows, macOS and Linux.
- `EditorBottomPanel` owns row rendering and the output control rail. `Text.textSelection` supplies pointer selection and keyboard copy. `UIClipboard` supplies the common clipboard path.
- Route Edit-menu copy and select-all commands to focused selectable text. On Linux, publish copied text through the existing Mado window manager.
- Keep formatted diagnostic strings at the point where both drawing and copying use them. Read the original log lines from the same buffer used by the Build Output rows.
- Copy All reads the current data when activated. Keep the existing lazy row identity and scrolling paths.

## Constitution Check

Studio owns the panel behavior. AdaUI and AdaPlatform own shared copy routing and native clipboard delivery. The change uses existing components and localization. The approved visual covers controls, selection and panel layout.

## Validation and Documentation

Exercise the rendered panel with a temporary diagnostic and build output, select and copy a focused row, and copy more rows than fit in the viewport. Test an empty panel. Verify the default locale and Russian accessibility labels. Update the existing Studio guide section and offline catalog. Use the existing test and snapshot harness where applicable, then obtain independent review.
