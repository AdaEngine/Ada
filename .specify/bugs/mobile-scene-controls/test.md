# Mobile Scene viewport and Properties panel verification

- **Assessment**: ./assessment.md
- **Result**: verified

The regression test failed on the baseline at the missing display mode button. With the fix, the same test verifies both top actions fit within a 248-point viewport, switches to 3D and back, and uses the empty panel action to return to the hierarchy. Red, Green and Refactor evidence is recorded.

BuildQueue #872 built the iPhone app. In the fully open landscape iPhone Duo simulator on iOS 27.1, the Russian UI showed the 3D grid and compass, the 2D return action, the no-selection prompt and the selected Root's transform fields. Selecting Root after using the empty panel's return action opened its properties. Clearing selection restored the empty panel. Returning to 2D restored the flat grid. On the light 3D background the mode label remained readable and the compass cleared the toolbar.

The isolated macOS Editor build ran 26 mobile workspace, localization and compass tests serially. The AdaUI snapshot suite also ran and produced a compact Properties panel with the full return button visible at 248 × 260 points. The localization, offline guide and scoped source checks passed.

The shared checkout includes duplicate declarations of `EditorCodeToken` and `EditorSyntaxHighlighter` in the AdaEditor target. The iOS and macOS verification builds used an isolated checkout with the task changes. The shared checkout's complete contributor validation remains blocked by those unrelated sources.
