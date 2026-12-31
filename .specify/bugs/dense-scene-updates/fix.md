# Avoid repeated work in large transform and mesh updates

- **Slug** — dense-scene-updates
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Avoid temporary allocations and repeated graph and draw preparation. Validate
the data needed for reuse, and fall back before publishing a partial update.

## Changes

| Area | Main files | Effect |
| --- | --- | --- |
| Component access | `UnsafeBox.swift`, `Query.swift`, `QueryTarget.swift`, `Ref.swift`, `World.swift` | Bind live rows without an owner allocation per borrowed tick. |
| Propagation | `BatchedQueryResult.swift`, `Chunks.swift`, `TransformSystem.swift` | Reuse the topology of stable forests and group journal writes. |
| Extraction | `Model3DExtractionCache.swift`, `MeshVisibility3D.swift` | Preserve source slots and motion across dense updates. |
| Camera pass | `VisibleMesh3DLists.swift`, `Main3DRenderNode.swift`, `Flat3DPipeline.swift` | Reuse validated draw order while refreshing transforms and bindings. |

### Mutable queries and change tracking

Each borrowed component reference used to construct two heap owners for
non-owning tick pointers. Borrow the pointers directly. Keep shared ownership
for resources and type-erased boxes. Bind the journal subscription at the
column and take the ID from the live row. In particular, a callback that
removes an entity can swap another ID into the same chunk. Publish changes
when an inout access ends, including when a throwing operation unwinds.

Specialize ordinary mutable pair iteration and the common single-column case.
Keep row filters, custom targets and tracked single columns on the general
iterator. Both paths observe changes in chunk length during ordinary iteration.
Only explicitly batched operations require stable structure during a callback.

### Transform systems

For independent transforms, evaluate the original tick predicates on aligned
columns and publish the resulting global IDs once per chunk. For a large
validated hierarchy, keep the parent indices and parent-first traversal across
updates. Validate world, relationship history, column keys and every chunk's
entity order before borrowing storage. Split only between independent trees.
Workers join before the system publishes changes in query order. Each dirty
descendant uses the newly written parent or recomputes from local ancestors
when the parent is clean. No component pointer survives the operation.

An incomplete or cyclic graph, a changed row layout or an unknown writer
falls back to the original traversal. The first dense traversal validates
the graph before writing. Smaller, isolated edits can still use the sparse
path without constructing a plan.

### Extraction and visibility

The bounded list of changed IDs can wrap in a single frame. A separate
component summary can still prove that only global transforms changed. For
ordinary geometry, validate the ID mapping and read the complete transform
column, preserving source slots and settling motion vectors after a stop.
Use the full extractor if membership, materials or eligibility change.

Consecutive compatible sources share part resolution. An unchanged camera
can reuse ordinary batches when the device, view, projection, culling inputs,
material revisions and source generation still agree. For motion, recheck
the visible sequence before rotating the instance ring. Copy current and
previous matrices in draw order and refresh per-frame bindings. Rebuild if
visibility changes, including when one entrant replaces one departing mesh.
Do not apply this shortcut to skinned or morphed geometry, placements, LODs,
decals, GPU occlusion, meshlets or shadow passes.

## Tests added or updated

- `UnsafeBoxLifetimeTests.borrowedColumn` checks aliasing and allocation count.
- `QueryIterationRegressionTests` checks swaps, growth, errors, copied ticks
  and ordered change notifications.
- `AdaTransformTests` exercises independent roots, batched flat writes,
  repeated edits and invalidation.
- `MeshVisibilityLOD3DTests.adjacentPlainMeshes` checks part sharing.
- `Model3DIncrementalExtractionTests` compares dense, static and moving
  results with a complete rebuild.

## Local verification

Focused serial runs with `swift test --no-parallel --filter` reproduced each
failure and passed after the fixes. [Test results](test.md) include the
combined command and counts.

## Deviations from assessment

None. The throwing-write regression is part of preserving observable changes.

## Follow-ups

These paths preserve existing scene, query and rendering behavior. They add
no user settings or required migration. Repeat the release benchmark when changing the
chunk layout or adding inputs to the main pass.
