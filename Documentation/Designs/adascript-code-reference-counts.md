# Reference counts and navigation in the code editor

Status — Approved for implementation.

Approval — The user explicitly approved the design and both-language menu mockup on 2026-12-01.

## Outcome

Ada Studio shows the number of source references above declarations of functions,
methods, variables at file and local scope, and properties in AdaScript and Swift.
Activating a count opens a menu with the reference locations. Selecting a result
opens its file and focuses the exact occurrence. The first release targets the
shared desktop workbench on Windows, macOS, and Linux. Mobile and browser editors
have separate language service paths.

## What counts as a reference

- Count occurrences resolved to the declaration in the current project.
  This includes calls and references to functions or methods as values. For
  variables it includes reads and writes. A compound assignment counts as one
  source occurrence. Multiple uses on the same line count separately.
- Count against current AdaScript project sources and open, unsaved buffers.
  For Swift, count from the current SourceKit-LSP analysis and index, using live
  buffers where the backend can resolve them. Exclude the declaration, import
  bindings, comments, string literals, and implicit engine calls. Dynamic uses
  that cannot be resolved statically are outside the count.
- Keep declarations distinct across modules, classes, and local scopes. An
  import alias resolves to its original declaration. An ambiguous member access
  contributes only when the receiver can be resolved to a declaration.
- `0 references` means the completed analysis found zero resolved occurrences.
  Withhold the number when analysis cannot establish a current count, including
  while the project loads, when parsing fails for the declaration, or when the
  relevant Swift index is unavailable or stale. Runtime entry points can show
  zero even when the engine calls them.

## Editor presentation

Use the above-declaration placement of [Zed's Code Lens](https://zed.dev/docs/languages/typescript#code-lens)
and the existing Ada Studio muted text color and code font. Align the label with
the declaration's indentation. Show localized singular and plural forms such as
`1 reference` and `2 references`. Cover zero and the Russian one, few, and many
plural forms. A positive count is a compact button with hover, pressed, open,
and keyboard-focus states. A zero count is informational text. When several
declarations share a source line, identify each count by name.

Labels are visual rows with an empty line-number gutter. Keep them attached to
the first visual row of the declaration when wrapping and hide them with the
declaration when it is folded away. Preserve source line numbers, breakpoints,
diagnostic positions, caret, selection, and the viewport anchor during edits
and count updates. Only the button intercepts pointer input. Text selection and
clipboard operations continue to use source text.

## References menu and navigation

Anchor a bounded, scrollable menu to the count. The menu shows each occurrence
from the same result set as the count. Group rows by project-relative file path,
then sort by line and column. Each row shows its line and column and a short
source excerpt with the reference marked. Keep all occurrences reachable on
narrow panes and in long lists.

Enter or Space opens the focused count button. Up and Down move through results.
Enter or a pointer click selects a result and opens the file at the referenced
range. Use the existing source-target navigation so an open buffer keeps its
unsaved text and the editor focuses and reveals the reference. Escape or an
outside click dismisses the menu, and keyboard dismissal returns focus to the
trigger. If a target changes or disappears, refresh or invalidate the result
before it can navigate to an outdated range.

## Ownership and data flow

[GravityWorkspace](../../Editor/Sources/GravityLanguageCore/GravityWorkspace.swift)
handles AdaScript definition lookup today. Its name and receiver heuristics are
useful for navigation; a reference count needs an unambiguous declaration and
source range. Build a reusable semantic occurrence index in the AdaScript
language core. Index lexical scopes, declarations and resolved references once
per relevant source revision and reuse the records for all visible declarations.
Provide per-document results with declaration ranges and the analyzed revision.

Publish results through the desktop source-tooling workspace and feed readable
annotations to [EditorCodeFileView](../../Editor/Sources/AdaEditor/UI/Editor/EditorCodeFileView.swift).
For Swift, use the existing [SourceKit-LSP client](../../Editor/Sources/AdaEditor/Tooling/SourceKitLSPClient.swift)
and `textDocument/references` with `includeDeclaration: false`. Verify local
bindings on the supported toolchains. Where needed, use semantically resolved
references from the open Swift document for locals. Keep unavailable or partial
results distinct from an empty reference set. Bound and cache requests for
visible declarations and invalidate them when the relevant buffer or index
changes.

Use the shared `EditorSourceReference` model for both languages. Normalize
positions against the target buffer, including SourceKit-LSP UTF-16 columns,
before calling the existing [source navigation](../../Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+SourceTooling.swift).
The shared AdaUI text editor owns placement and text geometry. Run analysis away
from the UI actor, coalesce updates during typing, and discard snapshots that
arrive for an outdated buffer or closed project. Update dependent AdaScript
files when a declaration, import, or unsaved use changes. Keep rendering work
proportional to visible rows.

## Acceptance and documentation

- Use a real AdaScript project with imports, aliases, duplicate member names,
  shadowed locals, functions used as values, and both reads and writes. Verify
  each declaration's count across files, including a confirmed zero and a source
  that cannot yet be analyzed. Cover unsaved edits, file deletion and renaming,
  and out-of-order results.
- Use a real, indexed SwiftPM fixture to verify cross-file methods, overloads,
  properties, locals, and unsaved edits. Cover an unavailable or stale index.
  Confirm that the count equals the number of menu results in both languages.
- Open a same-file result and a cross-file result, including one in an already
  open dirty buffer. Verify the exact selected identifier with CRLF and Unicode
  preceding the match. Exercise keyboard operation, menu dismissal, long lists,
  and results invalidated by edits or deletions.
- Exercise above-line placement and source offsets in the actual desktop editor.
  Check wrapping, folding, split panes, narrow windows, enlarged code text,
  English and Russian labels, existing syntax palettes, caret, click-to-line,
  breakpoint placement, selection and copy. Verify a representative large file
  during typing and scrolling. Record rendered evidence for each target platform.
- Add a user-facing explanation and verifiable AdaScript and Swift examples to
  `Editor/Documentation/EditorGuide.md` under **Explore and edit**. Explain
  the menu, the scope of a zero count, and Swift indexing. Regenerate the bundled
  guide and verify it with `python Editor/scripts/update-offline-documentation.py --check`.
