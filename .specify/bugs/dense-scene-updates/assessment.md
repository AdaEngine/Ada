# Redundant ECS work and visibility preparation in dense scenes

- **Result**: in-contract

On Windows Release, animate 40,000 ordinary meshes with a shared material. The
transform pass checks variadic filters per row and publishes every global write
individually. Once the entity journal wraps, extraction discards a complete
component-type history and revisits all mesh metadata. A stationary camera
also prepares the same main-pass lists each frame. See the accepted
[incremental extraction design](../../../Documentation/Designs/incremental-mesh-extraction-and-cascades.md).

With 4,000 trees of 68 nodes, every mutable query reference allocates two
non-owning tick boxes. Dense propagation also stages and validates the same
relationships repeatedly. Reproduce in ordinary systems with 10, 2,000 and
4,000 active trees, including real tracker clearing. Compare with the same
workload using full per-node validation before timing.

Preserve ordinary iterator mutation semantics, lifetimes, changed and added
ticks, journal visibility, world isolation, cycle and gap fallback, and final
matrices. Reuse requires a complete change history or a complete re-read of
the affected columns. Unknown writers, topology changes, animated geometry
and unsupported materials must retain conservative processing. Preserve motion
history, culling, material bindings, render quality and frames in flight. No
new public capability or changes to the benchmark workloads are required.
