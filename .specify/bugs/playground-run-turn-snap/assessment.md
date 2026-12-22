# Starter mannequin snaps while changing its running direction

- **Result**: in-contract
- **Reported** 2026-12-07

Holding Shift and changing from forward to sideways or back instantly
replaces the full facing quaternion. The in-place jog continues and the
body jumps by 90 or 180 degrees in one frame.

Use the shortest signed angular difference and advance the visual facing
toward movement at a bounded, time-based rate. Movement remains
camera-relative and responsive. The run loop keeps its phase through
turning and the controller retains idle, walk, jump, and airborne behavior.

The browser test plays the actual bundled controller and measures yaw
samples on a backward turn while sprinting. It must observe intermediate
angles, convergence, and the same jog clip across the turn.

## Files likely to change

- Editor/WebUI/assets/starter/ThirdPerson.ada
