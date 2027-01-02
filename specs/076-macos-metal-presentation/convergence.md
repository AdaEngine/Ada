# Convergence and paired measurements

- **Result**: blocked

The local Ada candidate implements two FIFO backbuffers on macOS, with single-slot reuse when a frame needs prior window color. The Red test reproduced lack of a spare on the baseline. Green and Refactor passed on the candidate. The native window, FIFO, resize, release and surface-retirement suite passed 11 tests. The scoped native GPU validation passed 14 tests, including pixel-for-pixel comparison with a camera UI and a window overlay. Independent review found no remaining source issues. The full contributor profile and promotion remain open. The Ada-only validation below used SAGA `059599562`. The combined candidate pins the merged [SAGA PR #23](https://github.com/AdaEngine/SAGA/pull/23) at `8d0e740e` in the engine, Editor, and Perihelion.

## Measurement

An instrumented local copy of that exact SAGA revision times `presentingSurface` admission, native drawable acquisition and the Metal copy. The harness runs real 1280 × 720 macOS windows on Apple M3 Pro with a fixed 2 ms simulated frame update delay. Two paired runs use a single clear or 24 clears per frame. Each trial discards its first 30 frames and records 150 acquisition samples. Each timing range below spans the two per-run results.

| Workload | Ada acquisition p50, old to new | SAGA gate p95, old to new | Frame start to display p95, old to new |
| --- | --- | --- | --- |
| One clear | 0.69–0.71 to 0.04–0.05 ms | 0 to 3.88–4.31 ms | 40.65–40.73 to 45.70–45.84 ms |
| 24 clears | 2.03–2.39 to 0.05–0.05 ms | 0 to 8.83–9.15 ms | 40.70–40.71 to 45.83–45.87 ms |

The window acquired every requested sample and median display intervals were close to 8.33 ms. One buffered light run yielded 148 positive display callbacks for 150 samples. These counters do not establish the number of compositor drops.

## Ada-only latency finding

The candidate reduces typical Ada acquisition wait. It shifts some waiting into SAGA and increases the tail of simulated frame-start-to-display latency by approximately 5 ms in both workloads. The 24-clear case is synthetic GPU pressure. A tagged input-event capture in a representative scene remains necessary to establish the approved latency criterion before promotion. The companion SAGA change now supplies a bounded two-present device queue and two native drawables per macOS layer.


## Combined measurements on the released SAGA pin

The same real-window harness compares one and two Ada backbuffers using SAGA `8d0e740e`, with two native drawable slots in both cases and no SAGA instrumentation. Each configuration ran six trials after 30 warm-up frames per trial. Numbers below are medians across the per-run statistics.

| Workload | Ada acquisition p50, one to two buffers | Frame-start-to-display p95, one to two buffers |
| --- | --- | --- |
| One clear | 0.90 to 0.11 ms | 32.40 to 32.37 ms |
| 24 clears | 0.92 to 0.05 ms | 32.44 to 32.43 ms |

The median display interval stayed at about 8.33 ms. The two-buffer loaded trials had a p95 range of 32.41–36.79 ms. The one-buffer loaded range was 32.38–35.03 ms. One two-buffer light trial produced 148 positive display timestamps for 150 samples. These are synthetic frame-start measurements with native presentation timestamps. A real tagged input-to-display capture and full contributor validation remain open.

The combined pin passed 11 native lifecycle checks covering two-buffer capacity, FIFO order, prior-color reuse, resize, close, and bridge progress. A separate 14-test Metal selection passed with the published SAGA revision, including byte-identical scene, UI and window-overlay pixels in a real window. The earlier instrumented [SAGA #20](https://github.com/AdaEngine/SAGA/issues/20) experiment separately observed the native presentation gate and drawable acquisition.
