# Hover exit cancels a captured resize drag

- **Result**: in-contract

The Editor agent composer and workspace divider tests move the pointer outside a narrow resize handle after pressing it. The container retains the mouse-down gesture target, then forwards hover exit through the modifier subtree. That exit cancels the very drag that still owns capture, so the resize callback receives no displacement.

Deliver hover exit to the hover observer without forwarding a mouse-leave cancellation into the still-captured subtree. Keep normal mouse-leave behavior for ordinary hover and explicitly deactivated controls.
