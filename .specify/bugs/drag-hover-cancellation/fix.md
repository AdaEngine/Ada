# Fix

Distinguish hover exit in the capturing subtree from normal mouse leave. When a previous hover modifier still contains the active capture, update hover state without cancelling the drag. Unrelated subtrees retain full leave handling.
