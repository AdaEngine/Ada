# Flight speed and zoom feedback in the 3D Scene View

**Desktop Ada Studio · Improvement 067 · Revision 1 · 2026-12-23 · Proposed**

[Rendered proposal, revision 1](preview.png) compares the same viewport during two gestures. The captions above the toolbar are review labels only. The existing toolbar and layout stay in place.

## User Scenarios & Testing

### User Story 1 - Adjust flight speed while looking around (P1)

An author crosses a valley quickly, then slows down to inspect a wheel. In a new 3D view, hold the right mouse button (RMB) without moving the mouse and roll up three regular notches. The view stays still and the left gauge reads 16.0 m/s. Release RMB and fly forward for one second. The camera travels 16 m. Repeat with Shift for 64 m. Roll down three notches with RMB held to restore 8 m/s.

### User Story 2 - See the distance moved by zoom (P1)

With no button held, roll up three notches, then back one before the gauge disappears. The camera moves forward 3 m and back 1 m. The readout changes from 3.0 m to 2.0 m. Wait for it to clear, then roll down once. The zoom-out icon appears with 1.0 m. The flight speed stays unchanged.

### Edge Cases

Switch gestures quickly, scroll over the gauge, lose focus while holding RMB, or change documents. Verify the next ordinary scroll always moves the intended view. Try fractional scroll events, horizontal-only input, a very small view, active terrain strokes and transform drags.

## Requirements

### Functional Requirements

- **FR-001** The active desktop 3D Scene View owns flight speed. Start at 8 m/s, keep the setting across RMB releases for that view's lifetime and leave other views independent. Preserve mouse look and existing WASD/QE movement. Shift temporarily multiplies travel speed by four. While shown, the gauge reflects effective speed including Shift.
- **FR-002** During RMB look, wheel up increases base speed and wheel down decreases it. Three standard notches double or halve it. Respect fractional motion and clamp base speed to 0.1–2048 m/s. No wheel movement of the camera in this mode. No hold delay.
- **FR-003** Ordinary scrolling keeps existing forward/backward travel, including Shift. Show the magnitude of net wheel travel in metres within this burst. Count only wheel movement. Use the sign of the net travel for zoom in or out, with zero at the starting point. Reset the counter on timeout, mode change or cancellation.
- **FR-004** Display a single slim, bottom-filled vertical gauge inside the left edge, with a dark backing, a Material running or magnifying icon and a localized numeric label below it. Use Studio warning and info accents respectively. Scale speed logarithmically across its range. Scale zoom logarithmically from zero, saturating the bar at 1024 m without limiting travel or the label. Show one decimal with extra precision for small nonzero distances. Use m/s and m in English and their Cyrillic equivalents in Russian.
- **FR-005** Update on each accepted vertical scroll. Replace the previous gauge immediately when switching modes. Hide after one second of inactivity, immediately on focus loss, view change or cancellation. Shorten the bar before sacrificing the label in a short view. Keep the status line, compass and toolbar clear. The gauge never takes clicks, wheel input or focus. No animation required.
- **FR-006** Ignore zero, horizontal-only and invalid deltas for this feature. Preserve input ownership during precise scrolling, unrelated button releases and cancellation. Respect existing editing guards and panel boundaries. Leave 2D, pinch, asset preview, game cameras, timeline data, Play and export unchanged.

## Success Criteria

### Measurable Outcomes

1. **SC-001** Both scenarios pass in a blank scene and a populated terrain scene. Check both speed limits, fractional inputs, diagonal movement and Shift. No camera translation comes from speed adjustment.
2. **SC-002** The next rendered frame shows the new reading. The first frame at or after one idle second has no gauge. No document edits, undo entries, selection changes, scene queries or layout shifts result from showing it.
3. **SC-003** Inspect normal and narrow views, light and dark scenery, English and Russian, default and enlarged text on supported native desktops. Verify both icons, extreme values and the compact state remain legible. Test focus loss during precise scrolling, panel scrolling and protected edits. No stuck RMB or input interception.

## Assumptions

One scene unit represents one metre. The free camera has no persistent orbit target. Measuring wheel travel works in empty space and over large terrain. Distance to the world origin would depend on map placement. Picking geometry could change the reading as objects cross the centre of the view.

## AdaEngine Design

This extends navigation in the existing desktop scene authoring workspace. The editor view owns the speed, temporary readout and cancellation. Window input owns button capture across wheel phases. No new saved settings, scene format, global shortcut or renderer changes. The same interaction applies on native Windows, macOS and Linux with a mouse. Web and touch controls are outside this revision.

### User documentation

Update [3D scene authoring](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneAuthoring3D.md) with the two gestures, units, reset behaviour, Shift and the three-notch example. Check the example in a fresh desktop project, verify the existing AdaEngine.md topic and StudioTerrain.md link, and check DocC and the offline guide before review.
