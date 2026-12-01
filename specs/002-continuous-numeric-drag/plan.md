# Implementation Plan — Continuous Desktop Numeric Drag

## Summary

Keep the existing numeric field gesture and acquire relative mouse capture after a horizontal drag begins. The field consumes horizontal relative motion until release or cancellation.

## Technical Context

Swift 6.2 language mode and SwiftPM. AdaUI owns gesture state; UIWindowManager arbitrates ownership and detects loss. Windows and macOS use native capture. The Linux X11 backend supplies relative motion and acknowledges native capture only on success. A denied capture permits ordinary visible drag.

## Constitution Check

The contributor approved the English design and its visual proposal. Use existing Studio components and numeric field history. Exercise the real field event path with Swift Testing, update the numeric field guide, run the contributed validation, and obtain independent review.

## Project Structure

- TextFieldAdjustmentViewNode.swift handles the movement threshold, delta routing, and gesture teardown.
- UIWindowManager.swift serializes relative capture against other owners and cancels its field on loss. UIWindow+InputEvents.swift preserves relative samples through batched routing.
- LinuxWindowManager.swift and LinuxInput.swift connect native X11 relative events to the shared input pipeline. Native focus and window teardown release owned capture. Windows and macOS keep existing native capture semantics, with targeted corrections if platform tests expose a gap.
- TextFieldAdjustmentTests.swift exercises a hosted numeric field through its window, including release, loss, capture refusal, and absolute fallback.
- Documentation/Designs/studio-numeric-fields.md and Editor/Documentation/NumericFields.md describe the approved behavior. Regenerate the offline catalog. The guide already appears in Editor/Documentation/EditorGuide.md.

## Validation

Run the focused AdaUI suite and the documentation check. Follow quickstart.md for rendered and native input evidence on Windows, Linux, and macOS. Record platform limitations with the actual results.

Linux uses XInput 2.1 or later through the existing X11 module. Install libXi in Linux setup, Ubuntu CI, native package prerequisites, and SwiftPM's apt provider list.
