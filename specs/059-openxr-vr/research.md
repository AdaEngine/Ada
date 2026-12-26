# OpenXR integration decisions

- Use an optional host with the offscreen world pattern in AdaImmersiveRenderer. The desktop swapchain loop cannot schedule a second simulation for the other eye. Reuse AdaSpatial grips and meter scale.
- Use Khronos OpenXR SDK 1.1.65 loader distributions and headers. Resolve the entry point at runtime to diagnose missing loaders. Isolate native handles in a C bridge. No OpenVR plugin or system selection change.
- SAGA owns Vulkan allocation. Scoped callbacks replace instance and device creation and choose the runtime GPU. Serialize queue-sensitive calls through the Vulkan device actor. A native pass copies encoded texels to a matching sRGB attachment. Match RGBA or BGRA channel order in the composite pipeline to avoid double conversion. A separate device would require inter-device synchronization.
- The PICO profile omits Meta metadata. Inspect both APKs separately and test on real hardware. AURA stays a follow-up.
