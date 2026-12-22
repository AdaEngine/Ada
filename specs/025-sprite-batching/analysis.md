# Traceability
| ID | Category | Severity | Source | Resolution |
| --- | --- | --- | --- | --- |
| A1 | Documentation | Resolved | plan.md validation, T005 | Use SpriteInstancing as the authored navigation to the updated comparison article and link both from the game guide. |
| A2 | Evidence | Advisory | spec.md SC-003, T006 | Use sequential samples and record both budgets even if a target is missed. |

FR-001 maps to T002/T004, FR-002 and FR-003 to T002/T003/T004, FR-004 and FR-005 to T001/T003/T005. T006 covers SC-001 through SC-003 and T007 covers completion. The checklists cover population, ordering, fallbacks and timing.

## Windows Vulkan measurements

Release, Ryzen 9 7900X, RTX 4070, 1280 × 720, seed 42, shake and effects enabled. Runs were sequential with background build and test activity. These are frame intervals, including presentation. Each full run used 300 warmup ticks and 3,600 samples.

| Enemies | View | Path | Average FPS | Median ms | p95 ms | p99 ms |
| ---: | --- | --- | ---: | ---: | ---: | ---: |
| 100,000 | Follow | Reference | 6.30 | 127.63 | 314.94 | 427.61 |
| 100,000 | Follow | Grouped | 125.35 | 7.92 | 10.41 | 13.41 |
| 100,000 | Overview | Grouped | 104.10 | 9.41 | 11.44 | 13.34 |
| 200,000 | Follow | Grouped | 87.52 | 11.40 | 14.24 | 15.40 |
| 200,000 | Overview | Grouped | 64.19 | 15.02 | 18.93 | 20.73 |

Both 100,000 grouped runs and 200,000 follow fit the 16.67 ms budget through p99. The 200,000 overview exceeded it by 2.26 ms at p95. All medians exceeded 6.94 ms. The 100,000 runs matched checksum 9cfc1deffbd4da09, 20,500 kills, 68 hits, 6,786 peak shots and 2,436 peak effects. No drops. Both overview runs retained all enemies across the sample window. Vulkan captures of each path confirmed 99,218 + 782 or 198,437 + 1,563 instances in the corresponding draws.

Two paired diagnostic runs per path sampled 100 intervals each at ticks 321–420, 3021–3120 and 3141–3240. Simulation advanced through intervening ticks without drawing them. Early follow improved from 10.38–13.82 to 142.46–150.86 FPS. Dense follow improved from 5.43–6.23 to 117.02–129.62 FPS. Overview improved from 2.70–3.28 to 100.66–107.52 FPS. Only early follow reached 144 FPS in one run. Its p95 exceeded 6.94 ms in both. Overview spent about 4 ms between extraction and batch observation and 2.6–3 ms on simulation alone. Instrument these stages separately before drawing conclusions about GPU execution.

### Repeat after background builds finished

| Enemies | View | Average FPS | Median ms | p95 ms | p99 ms |
| ---: | --- | ---: | ---: | ---: | ---: |
| 100,000 | Follow | 143.59 | 6.97 | 8.48 | 9.48 |
| 100,000 | Overview | 106.92 | 9.29 | 10.43 | 11.20 |
| 200,000 | Follow | 89.12 | 11.13 | 14.32 | 15.66 |
| 200,000 | Overview | 61.25 | 16.31 | 18.53 | 19.72 |

The repeat used the grouped path for the same 3,600 samples per run. Gameplay checks matched the first runs at each population. Both 200,000 runs returned dc862e590a26c935. At 100,000 the follow median missed 144 FPS by about 0.03 ms and p95 by 1.53 ms. Overview needs about 2.35 ms off the median. At 200,000 overview p95 exceeds the 60 FPS budget by 1.86 ms. The full reference follow run was taken under background load, so use the paired windows for comparisons.

A separate diagnostic cycled the two enemy groups between follow, overview and empty submissions for 280 frames. Counts matched on every frame. After six frames their capacities remained at 131,072 and 1,024. The two SAGA sprite tests passed on Windows Vulkan. The full standalone GPU run passed 511 tests before the last cleanup. Full contribution validation remains open.

- **Result**: ready
