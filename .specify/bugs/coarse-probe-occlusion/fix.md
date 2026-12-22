# Fix — preserve sky visibility on coarse receivers

An open mesh can have two central samples at zero distance on opposite sides of its surface. The scene field thickens that plateau. A sample one scene voxel from the receiver may therefore be negative even though the normal points out into the room. In facesNearSurface, require the distances half a step before and beyond such a sample to strictly increase for it to be considered an escape from the receiver. Preserve the gradient test and the other sample locations. A gradient alone leaked sky through the thin slab test.

The trace workgroup shares its origin, voxel size and the cached light of a blocked probe. Lane zero writes this data before the existing synchronization point. Inactive probes still reach every barrier. This changes neither the number of rays nor their distribution.

No public setting, schema, or controls change. The correction restores expected behavior under the existing dynamic illumination contract. No new usage instructions are required.
