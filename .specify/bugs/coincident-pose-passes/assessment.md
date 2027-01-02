# Duplicate traversal of independent clip poses and their only consumer

- **Result**: in-contract

A palette-only actor has no attached scene nodes or morph targets. Building an intermediate
dictionary of complete pose snapshots for this case repeats work already available while the
animation row is borrowed. In the 1,000 actor Windows trace animation cost 3.5 ms compared to
1.9 ms with a joined skin update. A follow-up trace puts eligibility checks at 0.44 ms, posed
bounds at 0.89 ms, and palette packing at 0.53 ms per frame. A small number of moving parents
can also reach thousands of child transforms via the sparse path.

Preserve clocks, joint transforms, graph events, LOD, modifiers, hierarchy writes, culling, motion
vectors and journal order. Use the existing general traversal on any mismatched join. Keep all
work in the current scheduling phase and join each independent batch before publishing writes.
No new model or gameplay API. Verify the amount of snapshot work, exact matrices, journal order,
and behavior with cross-linked skin owners and paused actors.
