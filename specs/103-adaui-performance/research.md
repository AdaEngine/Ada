# Measured workload

The unchanged Windows release on the RTX 4070 was profiled using LLDB and a separate
PerformanceStallProbe run. After dropping the first submission of each fixture and warm-up,
the editor ForEach was rebuilt on 60/60 measured blinks, and 60/60 scrolls. Its median
inclusive duration with probes enabled was 53.54 and 63.38 ms respectively. The two
intervals nest inside section invalidation. Do not add them. Samples of the whole process
also show environment copies in view construction and propagation. Recheck gains without probes.

The existing LazyVStack.reusingUnchangedRows contract handles row reuse with explicit values.
IDs alone miss text and selection changes. The accepted paint-only design permits scoped
caret updates. The baseline uses SAGA Vulkan and four in-flight submissions.
