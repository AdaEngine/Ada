# CORTAO Android Float trigonometry fix

`CortaoOccluderTable.rayDirection` now calls the existing `Math.cos(Float)` and `Math.sin(Float)` overloads. They route to `cosf` and `sinf` on Android. The ray directions, table dimensions and texture packing remain governed by the existing algorithm. The unused Foundation import was removed.

Android bq #407 supplies the pre-fix compiler diagnostics. The macOS comparison compiled both versions of the actual CPU table code and found equal values for all 16 ray vectors and all 9,216 masks. Independent review confirmed the platform dispatch and identical macOS trigonometric bit patterns for all 16 angles. Existing CORTAO tests are used for regression coverage.
