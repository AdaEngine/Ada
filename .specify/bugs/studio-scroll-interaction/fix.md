# Restore Studio scrolling and make visible thumbs draggable

Make caret reveal conditional on a text, explicit selection, or wrap-width change. Allow wheel hit tests to pass through reference labels and buttons. Keep wheel phases and mouse button capture independent in the container. A phased wheel gesture waits for a direction before choosing a scroll target if its opening event has no delta. Deactivation cancels captured wheel and thumb state so a restored panel accepts fresh input.

Use viewport-local thumb geometry for both drawing and interaction. Preserve the grab point, map track movement to the full content range, and keep the current focus. Clamp discrete wheel steps and route the wheel to the innermost matching viewport, with ancestor fallback at an edge. Invalidate the cached scroll measurement when a lazy list measures new row heights.

The Studio guide describes wheel and thumb use. The affected controls keep their existing position and thickness, and provide brighter hover and drag feedback.
