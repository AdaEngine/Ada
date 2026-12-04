# Animation asset viewport verification

- **Result**: verified

The focused Windows Swift test failed at both 940 × 520 and 420 × 300 before the fix. Its measured origin was (16, 43.06543), with a 16-point gutter on the sides and bottom. Green and Refactor passed both sizes with the viewport matching the document bounds.

The staged Windows Studio opened `Kimodo-RTX4070-Test.animlib` with its loaded humanoid and grid. The document pane measured 699 points wide. The animation viewport starts immediately below the 30-point tab row and shares the pane's left, right, and bottom edges. The screenshot confirms a square-cornered inner canvas and a single file title on the tab. Hiding the Model panel expanded the 3D canvas from 473 to 699 points wide. Showing it restored the panel and canvas widths.

The Windows images are saved as `animation-viewport-before-windows.png` and `animation-viewport-after-windows.png` in the session's visualization directory. This reproduction did not exercise a macOS or mobile executable.
