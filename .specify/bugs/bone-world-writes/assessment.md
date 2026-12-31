# Duplicate writes to the pose hierarchy

- **Result**: in-contract

The skeletal playback system computes the local pose before transform propagation. TransformSystem writes that local matrix into GlobalTransform on every changed bone even when ChildTransformSystem will immediately supersede it with the composed world matrix. Both writes reach the component change journal. ChildTransformSystem then allocates deferred commands for ordinary non-structural updates.

Preserve the current transforms, hierarchy propagation, change tracking, independent TransformSystem use and full per-frame poses, including external attachments. Reproduce duplicate world writes in a moving chain, test simultaneous edits, reparenting, transformless gaps and the single-system path, and compare the same game and model before and after the fix. No public API or asset changes.
