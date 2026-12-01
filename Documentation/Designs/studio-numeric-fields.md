# Ada Studio Numeric Fields

Status **Proposed**. Date 2026-11-30.

![Approved IK inspector mockup with the X field being dragged](assets/studio-numeric-field.png)

The contributor approved the visual proposal and requested the same interaction for
all editable numeric fields. This document proposes the production behavior for approval.
It updates the numeric-field design in the [Studio control rules](../../Editor/Documentation/Design/Controls.md)
and narrows the earlier [NumberInput draft](../../Editor/Documentation/NumberInput.md) to Studio's needs.

## Scope and rollout

Use the shared field for every first-party editable numeric text entry in Ada Studio.
Start with the IK inspector's XYZ contact offset, XYZW contact rotation, and scalar weights.
Apply the same control to native inspector scalars, numeric components and exported properties,
then migrate editable numeric fields in the other built-in panels, dialogs, asset editors,
and settings. Audit specialized fields including color channels, physics shapes, animation
graphs and timelines, texture and sprite settings, and locomotion. Use the same interaction
for editable scalar and vector numbers in the browser inspector. The browser has its own DOM
inspector and its currently available properties define the migration surface.

Dedicated range sliders, timeline tracks, read-only values, and text inputs for names or
identifiers keep their existing controls. The change applies to a typed numeric property or
numeric subfield of a compound property. Game and plugin UI authored using existing text or
slider APIs keeps its current behavior.

## Interaction and appearance

- On a click or tap, open the real text editor in the same footprint and select the number.
  Keep the existing field label or colored axis badge, use the theme's focus border and white
  dark-theme caret, and preserve normal selection, clipboard, and editing behavior.
- On the desktop, a primary press followed by at least five logical points of predominantly
  horizontal movement starts adjustment. Capture the gesture until release or cancellation.
  The threshold itself adds no delta. Right increases and left decreases from the starting
  value. Use field-specific sensitivity, with a starting value of 0.01 per three logical
  points for IK fractional fields. Keep fractional movement between events, quantize only
  as required by the owning field, and respond immediately when reversing at a bound.
  When native relative mouse capture is granted, hide the pointer and keep adjusting as
  the mouse moves beyond ordinary screen travel. Restore the pointer to its capture-entry
  position on release or cancellation. A refused capture leaves ordinary drag available.
- Draw a thin in-field scale only during adjustment. Use a filled track for a field with
  two finite bounds, such as an IK weight from zero to one. Use moving ticks around a
  fixed center marker for relative adjustment. The number remains readable and neighboring
  fields keep their positions. Use the existing Studio colors, fonts, Material Symbols,
  and X red, Y green, Z blue, W purple axis badges. Show the horizontal adjustment cursor
  on desktop while the pointer is visible, with room for a direction hint when the cell
  is wide enough.
- Tab focuses the field and Enter opens text entry. While the value display has focus,
  arrow keys adjust by the configured step. In text mode, Enter confirms and Tab or
  Shift+Tab confirms a valid value and moves focus. An invalid Enter keeps the draft,
  marks the field, and explains the correction. Leaving an invalid draft restores the
  committed value. Escape cancels the draft or active adjustment.
- On touch surfaces with these fields, a tap opens entry. A predominantly horizontal
  drag can adjust the value once the touch threshold is crossed, with vertical movement
  available for scrolling. Use at least 44 by 44 pt hit targets on iOS, adapting the
  row layout when needed. Announce the property name and axis, value, units, validation
  feedback and adjustment actions. Localize new UI text in English and Russian.

## Values, preview, and history

Field descriptors and the owning panel supply the number type, step, bounds, units, and
validation. Retain the current domain behavior for integer and unsigned values, floating
point, optional values and sentinels, and existing conversions between displayed units and
stored units. Preserve the precision of untouched values, including integers above the
exact range of a double. Text accepts signed decimals and scientific notation for
floating-point fields, with the locale's decimal separator or a point. Use the existing
property validator for typed out-of-range values. A typed IK weight outside zero to one
shows a validation error. Dragging stops at the applicable bounds. A field without both
bounds can still adjust within any one-sided constraint. Inspection and formatting alone
never write values.

The number updates while dragging. Where a field already has an interactive preview,
publish transient candidates through the existing render or authoring preview path.
Start from the owner's document and property identity, revision and complete original value.
On release, commit a valid changed result through the owning edit path exactly once or
update the local draft in workflows that already require Apply. Escape and lost capture
discard the transient candidate. Closing the document, switching selection, or receiving
a conflicting revision invalidates the gesture so its callback cannot write to a stale
target. A cancelled or unchanged gesture creates no undo entry.

For IK offset, adjust only the chosen coordinate. For IK rotation, derive each candidate
from the original quaternion with the selected component replaced, then validate and
normalize the whole quaternion using the existing IK rule. The normalized components
are the authoritative values for preview and commit. Retain the last valid candidate
when passing through an invalid quaternion during a drag. A commit creates one undoable
change to the whole quaternion. Use a transient rig preview while dragging because
`updateRig` commits a document revision on each successful call.

## Ownership and alternatives

Reuse AdaUI text editing, focus, input routing, capture, and accessibility. Extend the
shared AdaUI input path only where those primitives need a general capability. AdaEditor
owns Studio styling, typed field adapters, previews, and document transactions. The DOM
shell owns its corresponding control and uses the existing scene field codec and
document-edit path. Use the typed renderer or descriptor to select the control, including
for values currently represented by text drafts. Keep document serialization and
engine validation in their current owners.

A separate always-visible slider would duplicate the input in narrow XYZ and XYZW rows
and would require artificial bounds for coordinates. Wiring every pointer movement
to the existing commit callback would add revisions and undo steps during a single
gesture. The proposed field keeps the approved compact layout and uses a transient
preview followed by one change. The earlier draft's optional stepper buttons, soft
limits, speed modifiers, and public AdaUI numeric API are outside this improvement.

## Acceptance and user documentation

1. Exercise the real IK inspector with an editable rig. Verify click and typed decimal,
   both drag directions, the threshold, scale visibility, bounded weight behavior,
   quaternion normalization, cancellation, one Undo and one Redo, and save and reopen.
2. Verify representative native and browser entry points for an integer, a scalar,
   XYZ, and XYZW. Check invalid drafts, keyboard and focus, existing Apply behavior,
   property bounds, and a selection or revision change while a gesture is active.
   Audit built-in numeric entry points for consistent adoption.
3. Capture rendered verification on Windows and macOS, the browser, and the shared
   iPad workbench where these fields are available. Cover normal and narrow layouts,
   enlarged text, English and Russian, hover and pressed states, drag, focus, validation,
   and disabled state. Exercise tap, horizontal adjustment, and vertical scrolling on
   touch, including a compact XYZW row. Report any unavailable platform verification.
4. Add a short guide for Studio creators in
   `Editor/Documentation/NumericFields.md` and link it from
   `Editor/Documentation/EditorGuide.md`. Include a verified scene Transform example
   showing typed input, drag, and one Undo. Describe IK and browser or touch availability
   as shipped. Register the guide in the offline documentation generator, regenerate the
   catalog, and verify navigation and `python Editor/scripts/update-offline-documentation.py --check`.

Related designs [Animation IK](animation-ik.md), [Full Body IK](full-body-ik.md),
[Compact Studio Workspace](studio-compact-workspace.md), and
[Studio Interaction Flows](studio-interaction-flows.md).
