# Bug Assessment — Scene Rotation Rings

- **Result**: in-contract

## Report and reproduction

The contributor reports that the rotation gizmo looks strange. The prior Windows capture shows dark breaks through the colored strokes at crossings, and the red ring viewed almost edge-on appears as two outlined strands. Open the Windows viewport fixture, select the point light, switch to Rotate, and inspect where the rings cross and where one ring approaches an edge-on view.

FR-006 in the approved viewport specification calls for legible 4-point color strokes, with a 6.5-point dark outline and existing axis interaction. The Scene viewport currently fills independently extended quads for both passes and paints a complete outline and fill for each ring before moving to the next ring.

## Remediation and checks

Draw the ring outlines together below the colored strokes, paint the highlighted color last, and join the ring segments with shared vertices. When a projected loop is narrower than its outline, render a single stroke along its projected span. Keep the existing rotation shape data for picking and dragging.

Scope the change to the Scene viewport appearance in EditorTransformGizmo.swift. Add regression tests in EditorGizmoTests.swift for continuous joins, a single edge-on stroke, and the ring pass order. Check the Windows fixture in 2D and 3D. Preserve the previous worktree.
