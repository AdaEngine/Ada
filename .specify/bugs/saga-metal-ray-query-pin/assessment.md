# Bug Assessment — Metal ray query dependency pin

- **Slug**: saga-metal-ray-query-pin
- **Created**: 2026-12-10
- **Verdict**: Valid
- **Result**: in-contract

The Metal device reports fragment-stage ray tracing support. AdaEngine's existing hardware traversal test reports `supportsRayQueries == false` and uses `portable-shader-bvh`. The current SAGA pin predates fragment-stage ray query support.

The working tree already implements and documents Metal traversal. This repair updates the default dependency needed by that implementation.

SAGA PR #14 merged the render-stage capability in `0ec1175bc95feedeb6e77d1b02e94baf4545ae0f`. Pin that revision in the default engine and editor resolution and rerun the existing hardware/software parity and fallback checks. The existing [Metal parity specification](../../../specs/002-saga-metal-rendering-parity/spec.md) defines the expected behavior.
