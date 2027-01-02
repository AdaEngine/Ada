# Reuse native triangle winding rejection

Identify when a Vulkan query can accept opaque triangles without a programmable callback. Positive orientation is required for the single-sided shortcut. Recheck it on moving transforms and in the full preparation path, including every explicit placement. Retain the general candidate loop for mixed or filtered scenes. Keep the existing portable BVH and Metal behavior.

Use the same material data, lights and traversal masks. Preserve validated fallback pipelines when a specialized shader is unavailable or still compiling.
