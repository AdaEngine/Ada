# AdaScript UI Scene actions implementation plan

Approved design: [UI Scene actions in AdaScript](../Designs/adascript-ui-scene-actions.md).

1. Add script action transport and dispatch in VM and AOT. Verify a mounted
   Button invokes the selected script on the same entity after field writes.
2. Expose hover and focus transitions through existing AdaUI event paths.
3. Expose committed insertion and deletion from the TextField editing path.
   Verify replacement, IME, clipboard edits, and programmatic updates.
4. Add Inspector action bindings and verify rendered interactions. Update the
   UI Scenes user guide, navigation, and offline documentation.
