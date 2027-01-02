# Avoid repeated entity resolution during animated hierarchy propagation

- **Result**: in-contract

At 1000 animated models the release Player spends about 26 ms on ChildTransformSystem. Repeated world lookups to walk every edge and publish every global re-resolve row locations, component types and archetypes already bound by ECS query traversal. An update of a dense, complete forest should be possible with a bounded number of column traversals and without scalar inserts. A debug observer can distinguish visits to the fallback from batched writes.

Preserve final transform values, the component change journal, filter ticks, reparenting, partial updates, missing transforms and the safe cycle fallback. No entity references or pointers are cached between traversals or frames. Use an internal identifier-only iteration helper in AdaECS. Measure in the Fox scene and in the full game with gameplay enabled.
