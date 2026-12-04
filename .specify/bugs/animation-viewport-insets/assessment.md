# Animation asset viewport insets

- **Result**: in-contract

Opening the reported `.animlib` shows the file name both in the selected tab and above the asset workspace. The library editor wraps the shared viewport in a title stack with 16-point outer padding. The shared preview also rounds the canvas corners for animation libraries, while the existing rig editor presents the same workspace flush.

Apply the rig editor's existing layout to animation asset documents. The Model panel and viewport toolbar remain adjacent to the canvas. The regular imported-model preview continues to use its existing framing.

Verify the animation library viewport fills the available bounds at two document sizes using the real AdaUI layout. Capture the old and new Windows views with the reported fixture.
