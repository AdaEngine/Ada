# Excess draw splits for crowds sharing one skinned model

- **Result**: in-contract

A per-rig validation limit of 256 joints is also used as the page size for multiple rigs. On
Windows Vulkan that leaves 1,000 identical actors with 24 joints split into 100 main batches
before repeating the work in three cascades. The private SAGA backend already supports
read-only vertex storage. A release trial with larger pages achieved 6 batches for these
actors while preserving the original 576,000 triangles, poses, time offsets and shadows.

Keep the per-rig limit, compact small scenes and all public model APIs intact. Change only
internal packing, resource bindings and matching built-in shader declarations. Check the bytes
of current and previous palettes across page growth, reordering and shrinkage, and check the
camera and shadow output in Vulkan. Public maximum skin size, files and scene semantics stay
unchanged.
