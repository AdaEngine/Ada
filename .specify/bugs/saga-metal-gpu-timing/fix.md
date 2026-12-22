# Restore GPU timing on SAGA Metal

Metal and Vulkan both use the existing SAGA command-buffer timestamp capture when a completion handler requests timing and the device advertises timestamp queries. Metal takes a pair of samples at each boundary because the Apple M3 Pro returned zero for an end-only sample on the sky-visibility pass. The measured interval starts at the first pass start and ends at the final pass end. The live device's timestamp period converts the delta to seconds. A failed Metal counter sample returns no duration.

Unprofiled submissions keep their original commands. A rejected timestamp capture releases its resources and retries the original commands through the same submission path, including Metal draw grouping. Timing is still unavailable when the device cannot prepare the timestamp queries.
