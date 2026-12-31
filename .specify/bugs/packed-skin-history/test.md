# Packed pose history validation

- **Result**: verified

Windows x86_64, Swift 6.3.1, SAGA Vulkan on GeForce RTX 4070. A SwiftPM test copy in an external test workspace keeps the integration build separate from other engine changes.

The original implementation failed five history-buffer identity checks and three checks of the safe reuse interval. The rebuilt package passed it, including history readback and partial replacement. The contribution runner recorded Red, Green and Refactor. The reruns reuse the binary with matching Swift sources and normalized line endings.

Six GPU and settings tests passed, including comparison of skinned geometry and shadows to a static reference. The external probe also verified a page move with unchanged offset, switching from packed to standalone and back, and a visibility gap. The original model test assumed an unconditional three-slot cycle. It now verifies distinct slots for the full in-flight interval plus the additional history reader and verifies reuse at wraparound. After recompiling that test and relinking the package objects, all eleven focused model, motion, morph and constrained playback tests passed. No renderer implementation change was required for this assertion.

The separate application probe measures the entire frame. Its timing cannot isolate a change in the cost of palette uploads.

The platform matrix remains blocked in local preflight. Cross-platform verification and publication are pending.
