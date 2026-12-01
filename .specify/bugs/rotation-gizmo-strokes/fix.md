# Fix — Scene Rotation Rings

**Assessment** [Rotation ring defects](assessment.md)

The native Scene viewport uses shared join positions for the 4-point colored stroke and the 6.5-point border. Outlines render below the colored strokes. The highlighted axis renders after the other colors. The projected stroke gradually narrows to a centerline at grazing angles, with the cap extension narrowing at the same rate. Where two cross-sections intersect, the stroke is divided into simple triangles before tessellation.

The original projected ring points still drive hit testing and dragging. The viewport applies the new drawing to Rotate only. Move, Scale, and the drawing used by immersive and model previews retain their existing paths.

The scope includes EditorTransformGizmo.swift, EditorGizmoTests.swift and EditorRotationGizmoStrokeTests.swift. The additional regression exercises thin rings immediately above the merge threshold and checks for crossed cross-sections.
