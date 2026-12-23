# Two-axis scroll input for Swift and AdaScript

## Goal

Game code can pan a camera horizontally and vertically with a trackpad and
reserve Shift or a mouse wheel for zoom. Medival is the motivating example.
This engine change exposes input to games. Camera behavior and bindings belong
to the game and are outside this PR.

## Input contract

- `input.getScrollDelta()` returns a `Vector2` containing the signed sum of all
  gameplay scroll events in this frame. X is horizontal and Y is vertical.
- `input.getScrollDelta(precise, shifted)` selects events matching both Boolean
  flags exactly. Swift uses the labels `precise:` and `shifted:`. Precision
  and Shift come from each event. This supports mixed input in one frame.
- Keep the units and direction supplied by the platform. A missing axis
  contributes zero. Read the vector directly without scaling by frame time.
- Skip cancelled events, events with a nonfinite component and events owned
  by UI. A modal UI blocks scroll even with no named input actions.
- Repeated reads return the same value without consuming events. An empty
  frame or a filter with no matches yields the zero vector.

## Scope and compatibility

AdaInput owns accumulation over the existing event pool. Avoid a second event
buffer or per-event allocation. The AdaScript API catalog, interpreter and
native host expose both calls using the existing Vector2 representation.
Read the second component for vertical motion. This replaces the unpublished
`getScrollDeltaY` draft. Existing named wheel actions retain their pulse
behavior. All platforms use the same event contract without new device
drivers, permission requests or platform-specific gesture synthesis.

## Validation and documentation

Exercise both axes, fractional and opposing deltas, all four filter pairs,
invalid input, UI capture, modal dialogs, repeated reads, frame reset and
named wheel actions in AdaInput. Verify both call forms and both vector
components in interpreted and native AdaScript and check compiler support.

Update the input section in `Sources/AdaScripting/AdaScripting.docc/AdaScriptECS.md`,
linked from `AdaScripting.md`. Show an executable example of filtered panning
and zoom input. Check the example, DocC links and the regenerated offline
Studio guide catalog.
