# Scene Mesh Contract

1. Existing Model 3D payloads open without migration. New settings round-trip through YAML, nested scenes, and the native exporter.
2. The viewport creates a normal Model 3D object or updates a group with stable placements. A gesture publishes one scene history entry. Escape discards the draft.
3. Use the viewport grid for empty-scene placement. Paint and erase operate on eligible static surfaces and explicit instance groups.
4. Generated boxes and triangle colliders use the model's resolved scene transform and are cleaned up with the owner. Failed replacement preserves the last valid collider and reports the failure.
5. Decorative groups share compatible render data. Group placement records carry no independent physics state.
