# GPU timing completion on SAGA Metal

- **Result**: in-contract

The `CommandBuffer.addCompletedTimingHandler` contract reports GPU execution seconds when timestamps are available. The previous native Metal backend implemented it with Metal command-buffer GPU timestamps before its removal in `9bd2575d6`. The current SAGA bridge only requests timestamps for SPIR-V, even on a Metal device advertising timestamp queries. The Dynamic GI scene renders on Metal but cannot observe a `globalIllumination` timing sample.

Use the existing SAGA pass timestamp and readback path for Metal when the device advertises timestamp queries. Preserve unprofiled submissions and the existing behavior for unavailable queries. Verify that the existing Dynamic GI test obtains positive GPU time without altering its rendered image.
