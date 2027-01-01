# Repeated copies while preparing a moving instance list

- **Result**: in-contract

## Reproduction

A camera drawing 40,000 rotating cubes already needs only one indexed draw. Yet preparing that draw takes about 5 ms on a Ryzen 9 7900X, versus about 0.05 ms for encoding it. The renderer rebuilds each instance by calling append again. Even a single changed matrix causes a copy of the largest instance array held by that frame slot, including unused capacity after the view shrinks.

Prime every frame slot with three instances. Mark the uploaded bytes on both sides of the middle instance, then change only that instance. Check which bytes were uploaded and verify both matrices and the immutable attributes. Repeat with a smaller active range, then regrow it and compare with a fresh upload.

## Constraints

Keep every visible instance, the original order, the current and previous transforms, culling, in-flight ownership, material data, CPU buffer access and GPU results. Continue to refresh a camera after frames it skipped. Measure packing and transfer separately in the rotating-cube case. No new public setting, component or buffer format is needed.
