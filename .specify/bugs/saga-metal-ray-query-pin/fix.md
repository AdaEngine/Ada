# Bug Fix — Metal ray query dependency pin

Pin the merged SAGA PR #14 revision `0ec1175bc95feedeb6e77d1b02e94baf4545ae0f` in the root manifest and in both SwiftPM lockfiles. AdaRender's existing capability lookup recognizes the new Metal feature and allows older compatible SAGA checkouts to fall back. The Vulkan capability check remains independent.

The existing [hardware path tracing guide](../../../Sources/AdaEngine/AdaEngine.docc/Articles/3D/HardwarePathTracing.md) describes the fragment-stage requirement, the software fallback, and the per-camera diagnostics.
