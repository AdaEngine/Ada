# Reuse prepared ray-query geometry

The render node passes through the mesh extraction revision when it covers all inputs. A batch requires a revision and a known motion state. Extra proxies disable reuse. The extractor already drops revisions for untracked material or geometry changes, skinned meshes and moving explicit placements. It changes revisions when motion starts or settles.

- Keep the prepared tables only for a complete hardware scene. Verify material state revisions, the texture tile size and the emitter mode before reuse. Clear the cached batch before any fallible rebuild or partial upload. Software traversal keeps the existing work budget and hierarchy preparation.
- Skip caching when a raster overlay leaves any material out of the revision list. This covers live edits between cameras in a single extraction.
- Publish atlas size, texture keys and image owners together after successful readback. A failed read leaves the previous layout intact and the scene invalid for reuse until the next complete preparation.
- For a stationary batch, keep the placement, emitter and material tables unchanged.
- For rigid motion, compute the motion digest in the original order and update all placements when it changes. A view can skip frames, so the latest extraction delta alone cannot identify every changed transform. Regenerate the light table from the same local triangle words and identities, including the original degeneracy and overflow rules.
- Use the same digest function for full preparation and rigid updates. Preserve the structural and reconstruction digests across motion so denoising history and acceleration updates follow the existing contract.

This uses existing extraction data and changes no public API, scene setting or material format.
