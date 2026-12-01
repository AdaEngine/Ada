# Feature Specification — Continuous Desktop Numeric Drag

**Created** 2026-12-02

**Status** Draft for approval

## User Scenarios & Testing

### Keep adjusting a number at the display edge

A scene author drags the X coordinate to make a large adjustment in one gesture. After the horizontal drag starts, the pointer disappears and the field keeps showing its current value and adjustment scale. Further physical movement in either direction continues to change the value even when an ordinary pointer would have reached the display edge. The user can reverse direction without releasing the button. A stationary mouse leaves the value steady.

1. Click the X field and release inside it. The field opens for text entry with the number selected and the normal insertion caret.
2. Start a horizontal drag and move farther than the available width of the display in each direction without releasing. The value continues to follow the movement and stays subject to the field's bounds and step.
3. Release the primary button. The pointer returns near where the drag became active. The field keeps the last value and creates one undoable edit where the field already participates in document history.
4. Instead of releasing, press Escape, deactivate the window, or replace the selection while dragging. The pointer returns and the active preview is cancelled without an undo entry.

### Edge Cases

- A short click retains text editing. A vertical gesture follows the existing control and scrolling behavior.
- Reversing at a finite bound immediately changes the value in the opposite direction. Synthetic movement from acquiring, recentering, or releasing the pointer contributes zero.
- An acknowledged capture that is lost ends the gesture safely. If capture is initially unavailable or denied, ordinary visible drag remains available with its current behavior.
- A disabled or detached field cannot acquire capture. Leaving the document, switching selection, closing the window, and entering an incompatible focus state release an active capture exactly once.

## Requirements

- **FR-001.** Apply continuous relative mouse movement to shared numeric fields in the native desktop editor. Begin capture only for a valid primary-button horizontal drag after the existing movement threshold. Keep the existing sensitivity, step, domain validation, preview and scale as the field adjusts.
- **FR-002.** Hide the pointer only while the field owns acknowledged relative capture. On normal finish, cancel, or loss of the owner, restore visibility. Use the capture-entry position as the restore point while it remains available on screen. If the platform cannot restore that point, return the pointer visibly at a valid position.
- **FR-003.** After capture starts, consume relative horizontal movement in logical points. Preserve the pre-capture movement already applied. Ignore capture or restore warps, zero-motion samples, and the final button position as sources of delta. Keep existing press, release, cancellation, and undo semantics.
- **FR-004.** Ensure that focus loss, native capture loss, app deactivation, document changes, field removal and Escape all cancel an active gesture without stale writes. Release only this field's capture. Interaction belonging to another field, a viewport, or Play retains its own capture owner.
- **FR-005.** Preserve direct text entry, keyboard focus and the touch path. The current browser inspector and fields for nonnumeric text keep their input paths. Add the user-facing instructions to the existing numeric field guide.

## Success Criteria

- A real Windows Studio scene can change a Transform coordinate in both directions after moving farther than the available screen travel in a single press. The gesture hides the pointer at the threshold and restores it once on release. One Undo restores the original coordinate.
- Hold the mouse still while adjusting and verify the number stays steady. Exercise slow and fast movement, a reversal at a bound, Escape, window deactivation, and editing a different entity after cancellation.
- Run a shared input-path test with repeated motions at a fixed pointer position and a changed absolute coordinate at capture start and release. Verify that only intended movement is counted and that cursor ownership clears after an invalidation. Verify affected desktop platform paths, including scaled displays and the real native gesture where validation hosts are available.

## Assumptions

- The request refers to the native desktop fields shown in the Inspector. The change covers Windows, macOS, and Linux Studio where they use the shared numeric control. Touch and the separate web inspector follow their existing contracts.
- Continuing the drag means continuing to move the mouse horizontally. There is no automatic rate based on cursor position or the time the button is held.
- The pointer returns to the point where it disappeared. The field remains the visual target while adjusting.

## AdaEngine Design

The numeric-field design already specifies an active horizontal drag, a visible in-field scale and one final commit. This improvement changes the pointer behavior during that active gesture. It reuses the established native mouse-capture ownership and existing delta event path. AdaUI keeps ownership of the gesture, and the native backends own reliable movement and pointer restoration. Windows and macOS have relative capture paths. The current Linux native path confines and hides the pointer and still emits absolute motion. Linux delivery requires a real relative-motion path and a visible fallback when a host cannot grant capture.

The [visual proposal](numeric-drag-proposal.png) shows the same Inspector field before, during, and after the gesture. The active state follows the current Studio field, colors, and scale. The change suits compact Inspector rows because the mouse never needs extra layout space.

Update [Edit numeric fields](../../Editor/Documentation/NumericFields.md) and its desktop drag example. The article is already linked from the [AdaEditor guide](../../Editor/Documentation/EditorGuide.md). Exercise the example with the cursor hidden, a long drag, release, and one Undo. Regenerate the offline guide and verify it with python Editor/scripts/update-offline-documentation.py --check.
