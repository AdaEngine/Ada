# NumberInput for AdaUI and AdaEditor

Proposed for implementation on October 9, 2026. The new API names and
interaction rules below define the design contract.

`NumberInput` supports precise keyboard entry, changes in configured steps, and
scrubbing, where horizontal dragging adjusts the value.
It is primarily intended for Inspector fields such as coordinates, dimensions,
materials, lighting, physics, and animation. AdaUI owns the shared control.
AdaEditor owns Inspector styling and document history integration.

The references are the attached `number_input.mp4` and the `FeathersNumberInput` description.
They inform combined text entry and dragging, separate hard and soft limits,
and configurable precision and steps. The gestures, error handling,
API, and Undo rules below define the proposed AdaUI behavior.

## Existing implementation

AdaUI's [TextField](https://github.com/AdaEngine/Ada/blob/main/Sources/AdaUI/DSL/TextField.swift) supports
`Binding<String>` and `onSubmit`. In the
[Inspector](https://github.com/AdaEngine/Ada/blob/main/Editor/Sources/AdaEditor/UI/Editor/EditorInspectorSidebar.swift)
editable scalar fields without a dedicated control fall back to
`editorTextField`. Vector coordinates also use text fields.
[Animation graph fields](https://github.com/AdaEngine/Ada/blob/main/Editor/Sources/AdaEditor/UI/Editor/EditorAnimationGraphEditor.swift)
store a separate text draft and update the value when parsing succeeds.

[EditorComponentField](https://github.com/AdaEngine/Ada/blob/main/Editor/Sources/AdaEditor/EditorComponentRegistry.swift)
already distinguishes numeric field types and has a `minimumValue`.
The new control needs a consistent configuration for hard bounds,
soft bounds, steps, and precision. Preserve existing field constraints
during migration.

## Appearance and interaction

At rest, the field shows the number and an optional unit.
The property label stays outside the field. Vectors use separate X/Y/Z/W
fields with the existing axis colors. The unit appears as a separate visual
suffix outside the editable string.

| Action | Result |
| --- | --- |
| Click the number without moving | Enter text mode and select the whole number |
| Drag on an inactive field | Begin scrubbing after 4 logical points of movement |
| Drag over text in text mode | Select text normally |
| Enter in text mode | Commit the input |
| Escape | Cancel the current edit or drag |
| Tab / Shift+Tab | Commit valid input and move focus |
| ↑ / ↓ while focused | Increase or decrease by `step` |
| − / + buttons, if enabled | Change by `step` |
| Shift while scrubbing or stepping | Precision mode with a 0.1 multiplier |
| Alt / Option while scrubbing or stepping | Fast mode with a 10 multiplier |

Precision mode takes priority when both modifiers are held.
Modifiers apply to scrubbing and stepping. Numbers typed by hand are parsed
directly. The minimum effective step for an integer field is 1.

Use a horizontal resize cursor over the scrubbable area and a text cursor
in text mode. Give the field distinct hover, focus, drag, error, and disabled
states. Stepper buttons are optional. When enabled, reserve their space so
the number stays put on hover. Disable each button at the corresponding
hard limit.

In v1, the mouse wheel scrolls the Inspector. Scrubbing works with ordinary
pointer movement, without unbounded dragging or system cursor warping.

## Hard and soft limits

**Hard limits** define the values the control may write through the
binding. They apply to typing, pasting, scrubbing, keyboard steps, and
stepper buttons. Limits are inclusive, and either side may be omitted.
On commit, a valid number outside the range is clamped to the nearest
bound and the field displays the resulting value.

**Soft limits** define the working range for scrubbing only. They let users
quickly choose common values while retaining the ability to type a larger or
smaller number. Keyboard steps and buttons use hard limits.
If a soft bound is omitted on one side, only the hard limit applies there.

For example, light intensity has a hard range of `0…100` and a soft range of `0…10`.
Starting from `5`, dragging can reach `10`. Typing can enter `25`.
Committing `150` stores `100`.

### Scrubbing from outside the soft range

A value entered beyond a soft bound should stay where it is when the gesture
begins. Apply a directional limit.

- At `25` with a soft maximum of `10`, dragging right leaves the value at `25`.
  Dragging left decreases it gradually through `25 → 24 → 23 → … → 10`.
- After entering the soft range, further scrubbing stays within it.
- Apply the symmetric rule to values below the soft minimum.
- Enforce hard limits at every update, including movement outside the soft range.

A configuration is valid when both bound pairs are ordered, the soft range fits
within the hard range, and all supplied numbers are finite and representable
in the value type. Equal bounds are valid and fix the field at one value.
An invalid configuration should report a diagnostic and disable editing.
Preserve the supplied bounds and keep the application running.

The external model validates writes from scripts, scene loaders, and other APIs.
The control displays invalid external values as errors and keeps the model
untouched during rendering.
For a finite value outside the hard range, the next successful edit normalizes
the result. For NaN or Infinity, disable scrubbing and stepping while allowing
text entry to restore a valid number.

## Step size, sensitivity, and precision

Each setting controls a different part of numeric input.

| Setting | Purpose | Proposed default |
| --- | --- | --- |
| `step` | Increment for buttons and arrow keys | 1 |
| `dragStep` | Increment per logical point of horizontal movement | 0.01 for Float/Double, 1 for Int |
| `fractionDigits` | Maximum decimal places shown at rest | 3 for Float/Double, 0 for Int |
| `valuePrecision` | Round the stored value to this many decimal places | Unset |
| `showsStepper` | Show − / + buttons | false |

`step` and `dragStep` must be positive and finite. For `Int`, configure
integer steps and keep results integral after applying modifiers.
Clamp overflow at the type bounds before writing to the binding.

In normal mode, horizontal movement of `dx` changes the value by `dx × dragStep`.
Precision and fast modes apply their multipliers to this increment. Accumulate
movement with enough precision to retain frequent small pointer events after
rounding. Pressing or releasing a modifier mid-gesture changes the sensitivity
of subsequent movement while keeping the current value continuous.

After hitting a bound, movement in the opposite direction changes the value
immediately. Discard excess movement beyond the bound.

`fractionDigits` applies only to display. Showing `1.235` leaves the stored
value `1.23456` intact. Enter text mode with a representation that can round-trip
the original number, and leave the model untouched when the user commits
without changing the text.

With `valuePrecision` set, round new values to the configured number of decimal
places, with half values rounded away from zero. Then apply hard limits and
directional scrubbing limits. A bound takes priority over rounding, so a maximum
of `0.995` may be stored as `0.995` even with precision `2`.
Reject a step smaller than the precision increment if it cannot change the
representable value. Int precision is fixed at 0.

Formatting trims trailing zeroes and displays negative zero
as `0`. Gesture arithmetic uses unformatted values.

## Text entry and errors

Keep the draft text separate from the numeric binding. Intermediate inputs
`""`, `"-"`, `"."`, and `"0."` stay as drafts without becoming zero.
V1 applies typed values on commit, while scrubbing updates values continuously
for live scene previews.

For Float and Double, accept an optional sign, decimals, and scientific notation.
Accept a period or the current locale's decimal separator. Reject grouping
separators and ambiguous combinations of separators.
Use the same rules for paste. For Int, reject fractions and scientific notation
and parse large integers directly to preserve precision.
Formulas and automatic unit conversion are outside v1.

Pressing Enter with invalid text keeps the field in text mode and shows an error.
The binding retains its previous value. On blur or Tab, discard an invalid draft,
restore the latest model value, and let focus continue.
Escape discards the draft silently.
NaN, Infinity, and parsing overflow are always invalid.

## Edit lifecycle and Undo

The control reports the start and end of an interaction. Writes to the binding
provide intermediate values, and completion distinguishes `committed`,
`cancelled`, and `interrupted`.

- Scrubbing begins after the movement threshold, writes intermediate values
  during the gesture, and commits on pointer release.
- Text editing starts when the field enters text mode, writes once on successful
  commit, and ends on commit or cancellation.
- A button or a single arrow press completes one operation.
  Group key repeat through key release.
- Escape during scrubbing restores the value at the start of the gesture
  and ends the operation as `cancelled`.
- Lost pointer capture or window deactivation cancels scrubbing.
- A document change, a selected entity change, or an external binding update
  ends the interaction as `interrupted`. Preserve the new external result
  and discard the outdated edit.

AdaEditor keeps one snapshot from before the operation, shows intermediate
scene updates, and records one final history step. Cancelled operations and
edits with no net value change create no Undo step. After an interruption,
discard the old snapshot to preserve the new document or external revision.

The current [EditorDocumentHistory](https://github.com/AdaEngine/Ada/blob/main/Editor/Sources/AdaEditor/UI/Editor/EditorDocumentHistory.swift)
stores snapshots for individual changes. Scrubbing needs transaction grouping
so intermediate movement travels through preview updates and the final change
enters history once. The reusable AdaUI control stays independent of AdaEditor
document, entity, and history types.

## Proposed Swift API

This API sketch describes the proposed addition. `NumberInput<Value>`
and its typed configuration support `Int`, `Float`, and `Double`.
Int semantics preserve precision by operating on integers directly.

```swift
@State private var intensity: Double = 5

NumberInput(
    "Intensity",
    value: $intensity,
    configuration: NumberInputConfiguration<Double>(
        hardMinimum: 0,
        hardMaximum: 100,
        softMinimum: 0,
        softMaximum: 10,
        step: 0.1,
        dragStep: 0.01,
        fractionDigits: 3,
        valuePrecision: nil,
        showsStepper: true
    ),
    onEditingBegan: { /* Begin editor transaction. */ },
    onEditingEnded: { outcome in /* Commit, cancel or interrupt. */ }
)
```

Configuration is a value type. The control's runtime node owns mutable input
and gesture state and preserves it through ordinary View updates.
Styling controls appearance and keeps numeric behavior consistent.
Use the label for accessibility. Add the unit suffix through the style or
an editor wrapper.

## Inspector integration

First cover `.int` and `.float` scalar fields and individual vector axes in
Transform. The same control can later serve lighting, materials, physics,
and animation. Migrate panels without changing scene serialization rules or
automatically clamping values in saved scenes.

The first use cases can start with these settings.

| Property | Hard limits | Soft limits | step / dragStep | fractionDigits |
| --- | --- | --- | --- | --- |
| Position X/Y/Z | No additional limits | No additional limits | 1 / 0.1 | 3 |
| Rotation in degrees | No additional limits | −180…180 | 1 / 0.5 | 2 |
| Light intensity example | 0…100 | 0…10 | 0.1 / 0.01 | 3 |
| Roughness / Metallic | 0…1 | 0…1 | 0.01 / 0.005 | 3 |
| Element count, Int | 0…10000 | 0…100 | 1 / 1 | 0 |

These are interaction presets. Component-specific constraints take priority,
and the table imposes no new engine requirements.
Keep angle values as entered without automatic modulo 360 normalization.
Allow each Scale component to define whether negative values are valid
and what lower bound applies.

Pass numeric metadata through the field descriptor independently of
the label text. Map the existing `minimumValue` to the hard minimum.
Read-only fields disable gestures and step actions.

## Platforms and accessibility

Implement the shared control in AdaUI independently of SwiftUI, AppKit, and UIKit.
The first integration is the desktop Inspector. Mouse and keyboard input must
follow existing AdaUI event and focus routes.

On touch devices, tap to enter text mode. Start scrubbing only from a dedicated
area or after a long press so vertical scrolling stays available.
Validate touch support in a separate stage.
Keyboard and accessibility increment and decrement actions provide alternatives
to dragging. Announce the label, value, unit, error, and hard limits.
Use X/Y/Z/W letters alongside the axis colors.

## Acceptance criteria

1. Clicking opens text entry, and movement below the threshold preserves the value.
   Selecting text in an active field stays in text selection mode.
2. With hard `0…100` and soft `0…10`, entering `25` stores `25`, and entering `150`
   stores `100`. Buttons and arrows can exceed the soft range within hard limits.
3. Scrubbing from `5` stops at `10`. From `25`, dragging right preserves the value
   and dragging left reduces it with no initial jump. Reversing away from a bound
   takes effect immediately.
4. Scrubbing speed is independent of event frequency and physical display scale.
   Changing Shift or Alt mid-gesture keeps the value continuous.
5. `-`, `0.`, invalid paste, and overflow leave the binding untouched.
   Enter, Tab, blur, and Escape follow the specified rules.
6. Display formatting preserves the model, and re-committing unchanged text
   retains the exact value. Int stays precise above `2^53` on 64-bit platforms.
7. One gesture with many updates creates one Undo and one Redo step.
   Escape restores the starting value, and returning to it creates no Undo step.
8. Changing the selected object, receiving an external revision, or closing the document
   during an edit preserves the new object and prevents stale writes.
9. Saving and reopening the scene retains the final number, and Play uses the same
   value. The local field draft stays out of serialization.
10. Values and buttons fit in a narrow Inspector, in light and dark themes, and
    at different display scales. Disabled and read-only states and configuration errors leave the model untouched.

Use Swift Testing in AdaUI to check numeric rules, runtime-node tests for the actual
event route, and AdaEditor tests for history, descriptors, and persistence.
Before release, visually verify the Inspector using mouse and keyboard.
For later touch integration, separately verify launch in Simulator, input,
and interaction with scrolling.
