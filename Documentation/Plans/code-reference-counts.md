# Code reference counts and navigation implementation plan

Approved design: [Reference counts and navigation in the code editor](../Designs/adascript-code-reference-counts.md).

1. Add semantic AdaScript reference indexing. Test local bindings, scoped names,
   imports, inferred receivers, and source ranges with project fixtures. Connect
   results to the existing workspace, including invalidation for live buffers.
2. Add a Swift SourceKit-LSP provider for callable and variable declarations and
   their reference locations. Preserve current, incomplete, and failed search
   states. Normalize target positions and validate real indexed SwiftPM fixtures.
3. Render reference buttons above source rows in the shared AdaUI editor. Update
   visual-row geometry, scroll offsets, hit testing, and folding without changing
   source positions. Verify input and layout through the text editor tests.
4. Use the same result set for counts and reference menus in both languages.
   Reuse source-target navigation and verify file opening, keyboard controls,
   exact selection, and stale-result handling in the desktop workbench.
5. Update [the editor guide](../../Editor/Documentation/EditorGuide.md) and its
   offline snapshot with both language examples. Run focused, downstream, and
   contribution checks. Capture both menu and navigation states in Studio on
   Windows, macOS, and Linux for independent review.
