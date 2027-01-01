# Reuse state within the opaque draw list

- Cache the resolved resource snapshot while the encoder state stays unchanged. Keep attachment loads separate from the first clear and keep all owners alive for deferred execution.
- Bind the view and material once for adjacent direct rigid draws with the same material and layout. Pass instance offsets in the draw arguments. Keep indirect, animated, decal, graph and meshlet handling on the existing paths.
- Batch consecutive untextured opaque emitters when only emission RGB differs. Store RGB and the original tangent bit in unused per-instance texture flags. Track all contributing materials for invalidation. Do not combine parts with meshlets, even when meshlet culling is disabled.
- The companion SAGA change validates each new geometry range and reuses the plan for adjacent draws with the same read-only state. It preserves resource pins and allows bounded overlap for Vulkan presentation on Windows.

These changes use the existing draw and material APIs. They do not require new scene settings or a new content workflow.
