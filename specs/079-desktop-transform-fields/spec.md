# Desktop scene Transform fields

**Work item** `079-desktop-transform-fields`
**Created** 2026-12-29
**Status** Draft for design approval
**Input** Apply the field styling from the supplied mobile Properties screenshot to native desktop Studio.

## User Scenarios & Testing

### Edit a transform in the scene Inspector (P1)

Select a scene entity and expand Transform. Position, Rotation and Scale use dark rounded input surfaces, thin borders, inset colored axis badges and tabular numeric values. The user can type or drag a value, see the viewport update and undo the edit. Live Play values use the same visual grouping with read-only styling.

### Resize the Inspector while inspecting a scene (P1)

Start with a wide Inspector, edit Position X, then narrow the panel while it has keyboard focus. The axes remain ordered, the fields wrap as available width decreases, and the caret, draft and keyboard traversal follow the same field. Restore the width and confirm that all applicable axes appear on one line per property when they fit.

## Requirements

- **FR-001** Apply the screenshot's field treatment to Position, Rotation and Scale in the existing Transform section of the native desktop Scene Inspector. Use the existing desktop palette, component header, localization and bundled monospace font. Desktop fields stay within the 26–32 point control height range.
- **FR-002** Give X, Y, Z and W inset badges in Studio's red, green, blue and purple accent colors, with the axis letters always visible. Provide visible hover, editing, adjustment, validation error and read-only states. The field border and white caret remain visible when focused.
- **FR-003** Fit as many complete axis cells as the panel accommodates. Keep quaternion axes in one row when all four fit and lay them out two by two at widths that support two or three cells. Keep equal cell widths and logical keyboard order. Support the existing minimum Inspector width of 220 points.
- **FR-004** Reuse the existing numeric input, viewport preview, terrain submission, validation and undo paths. Preserve field identity when rows reflow and use the same underlying values and axis assignments for previously authored projects.
- **FR-005** Limit this visual change to the native desktop scene Transform fields. Desktop Studio includes macOS, Windows and Linux.

## Success Criteria

- **SC-001** Compare the Inspector at 420, 300 and 220 points against the proposal. Verify that every axis remains reachable, representative signed and decimal values are legible, and English and Russian labels fit.
- **SC-002** Verify pointer drag, keyboard entry, focus and caret, invalid input, undo and the live read-only presentation through the actual Inspector. Resize during an edit and confirm that it still commits to the intended axis.
- **SC-003** Review rendered native desktop evidence for the affected states and record the platforms exercised.

## AdaEngine Design

The desktop Scene Inspector continues to use its existing component section and owns the reflow of its Transform rows. Reuse the mobile field treatment shown in the request through the shared numeric control, with desktop theme and sizing. The desktop layout at each reference width is shown in the [rendered proposal](proposal.png).

### User documentation

Update the existing [Inspector groups and scene hierarchy](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md) guide. Describe how to edit an axis and continue editing as the Inspector narrows. Keep its existing DocC navigation and regenerate the applicable offline catalog. Verify the guide links and offline snapshot with the repository documentation check scripts.
