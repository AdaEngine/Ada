# Avoid rebuilding the same draw bindings within one pass

- **Result**: in-contract

## Reproduction

In the 1440 × 810 Windows Vulkan benchmark, successive Main3D draws repeatedly bind the same view resources, material textures and samplers. A capture of 190 Pica Pica draws spends about 1 ms building deferred commands alone. The 450-draw Many Lights view takes over 2 ms even when consecutive draws change only a single uniform and an instance offset. The encoder currently snapshots dictionaries of owners, then resolves the same layout slots on the device queue for every draw.

## Constraints

Keep pass order, all original transforms, visibility, geometry, material parameters, shader sampling and submission validation. Preserve the existing GPU and CPU contracts, deferred resource lifetimes, view identity, attachment loads, pipeline layout changes, offsets, failed lookups, indirect paths and backend fallbacks. Avoid redoing work when the inputs are demonstrably unchanged. Verify with a real renderer test, before/after command counts, image checks and paired release timings. No new public capability or scene setting.
