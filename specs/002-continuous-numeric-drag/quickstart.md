# Verify Continuous Numeric Drag

1. Build and launch desktop Studio with a temporary scene containing a selectable entity.
2. Select the entity in the hierarchy. Click Transform Position X, enter 2.5, and press Enter.
3. Press X and drag right farther than the display is wide. Confirm that the pointer hides after the threshold and that X keeps changing. Pause and reverse direction while holding the button. Confirm that the value is steady while paused and decreases when moving left.
4. Release. Confirm that the pointer returns near the capture position and that one Undo returns X to 2.5.
5. Repeat and cancel after each of these actions on a fresh gesture: Escape, switching window focus, and changing the inspected selection. Confirm the preview reverts and the pointer returns.
6. Confirm a bound can be reversed immediately, short clicks still select the value for typing, and the behavior is consistent on a scaled display. Capture screenshots during adjustment and after release. Record which platforms, scale, and states were available.
7. Run the focused TextFieldAdjustmentTests suite and the offline documentation generator with --check.
