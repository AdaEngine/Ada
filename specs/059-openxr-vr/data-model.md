# Session data

A session owns the runtime instance, system, bound Vulkan queue, local or stage origin, action spaces and two color swapchains. Begin on READY. Stop on STOPPING. Retire on exit, device or instance loss. A frame owns one predicted time, two views and acquired images only until release. A tracked controller has a side, grip, aim, velocity, active flags, axes, buttons and haptic output. Invalidate lost samples, cancel grabs and require a new edge. No persistent motion records.
