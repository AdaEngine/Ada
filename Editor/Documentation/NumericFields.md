# Edit numeric fields

Click a numeric field to select its current number. Type a replacement and press
**Enter**. In the Russian interface, you can enter a decimal with a comma or a point.
**Esc** restores the previous value. **Tab** confirms a valid value and moves focus.
While a number field has keyboard focus, use the arrow keys to change it by one step.

To adjust a field with a pointer, press it and move horizontally. Move right to
increase the number or left to decrease it. The field shows a scale during the
gesture. A weight like **Position Weight** has a filled scale between 0 and 1.
Coordinates show moving ticks. Release to finish, or press **Esc** to cancel.
Use **Edit > Undo** to undo a completed change in the document. In forms with
an **Apply** button, the field updates the draft for that form.

## Try it in a scene

1. Select an object in the scene hierarchy and find **Position** under **Transform**.
2. Click **X**, type `2.5`, and press **Enter**.
3. Drag **X** to the right, then release. The X coordinate increases.
4. Choose **Edit > Undo** to restore X to `2.5` in one step.

In the desktop IK inspector, the contact offset has three separate coordinates.
The contact rotation has four quaternion components. Studio normalizes the whole
rotation when you edit a component. The web scene inspector supports numeric fields
for the scene properties it exposes. On a touch screen, tap a field to type or drag
horizontally to adjust it. Swipe vertically to scroll the inspector.
