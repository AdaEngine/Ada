# Scale-independent normals in the PBR vertex shader

- **Result**: in-contract

A rotating Fox.glb at scale 0.01 moves between lit and dark facets. The PBR shader discards the model and skin rotation when the absolute determinant of their basis is at or below 0.000001. For an orthogonal basis uniformly scaled by 0.01, roundoff alone can cross that threshold. Scale must not affect the lighting of otherwise identical world geometry.

Compare normal-view GPU images for geometrically equivalent rotated meshes expressed in meters and centimeters. Keep the existing fallback for singular matrices and orientation of mirrored instances. Verify main and shadow rendering in the crowd and existing SAGA tests. No render settings, formats, pipeline bindings or new public APIs are required.
