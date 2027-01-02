# Select and Copy Studio Diagnostics

## User Scenarios & Testing

### User Story 1 — Copy a diagnostic or build message (P1)

A desktop Studio user selects part of a diagnostic or build message with the pointer and copies it with the platform keyboard shortcut. The clipboard contains the selected text exactly, including paths and non-ASCII characters.

1. **Given** a Problems row with a compiler diagnostic, **when** the user drags across the message and presses Ctrl+C or Command+C, **then** the clipboard contains the highlighted substring.
2. **Given** a long Build Output line, **when** the user scrolls horizontally, selects text, and copies, **then** the clipboard contains the selected substring and the output remains scrollable.

### User Story 2 — Copy several diagnostics or build messages (P1)

A desktop Studio user copies the displayed diagnostics or build output in one action to share the full conversation with the compiler.

1. **Given** a panel with rows, **when** the user invokes Copy All, **then** the clipboard receives all rows in display order with newline separators, including rows outside the viewport.
2. **Given** an empty panel, **when** the user views its controls, **then** Copy All is unavailable and the existing status remains readable.

## Requirements

- **FR-001** Enable read-only text selection for Problems and Build Output rows on native desktop Studio.
- **FR-002** Give the focused row the platform copy shortcut. Selection, scrolling, build actions, and any existing diagnostic navigation remain available.
- **FR-003** Add a Copy All action to each requested panel, using the existing output controls, clipboard service, Material Symbols font, theme and localized accessibility labels. Copy All includes diagnostic severity, path, position and message in Problems and raw log lines in Build Output.
- **FR-004** Keep rows virtualized and preserve line formatting, diagnostic severity color and full-length log messages.
- **FR-005** Scope the interaction to desktop Problems and Build Output. Use the existing panel positions and scroll rail.

## Success Criteria

- **SC-001** Exact text, including Cyrillic and whitespace, can be pasted from a selected diagnostic and build row on the native desktop path.
- **SC-002** Copy All yields the complete ordered text, including rows outside the viewport, and leaves the clipboard intact for an empty panel.
- **SC-003** The focused and selected states use Studio's existing theme, and scrolling and build commands still work.

## User Documentation

Update the output panel section of `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md`, which is already linked from the DocC landing page. Include an example of selecting a diagnostic, using the platform shortcut and copying a full log. Run the scoped documentation checks and update the Studio offline documentation catalog if the authored guide is included in it. Verify the shown interaction in desktop Studio with a real failed build.
