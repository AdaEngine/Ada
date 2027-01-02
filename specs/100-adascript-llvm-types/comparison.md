# Native scalar performance

**Finding.** The new LLVM backend cut the time for a batch of movement calls by 46.18% against the previous LLVM build. The median world update at 120 actors improved by about 3 microseconds. The 512-actor result did not repeat. The direct comparison with typed C11 gives no clear advantage to either generator. Keep both choices available and keep ordinary C11 as default.

## What changed

One [source module](../../Benchmarks/AdaScriptTypedIR/scalar_workload.ada) runs in all builds. The old LLVM generator (A) selects only `damage` and `adjusted`. New typed C11 (B) and LLVM (C) additionally select `advance` and `canHit`. The update calls both of those through the checked entry for every actor. The loop, query, component access, temporary list, record and frame retirement still use ordinary native code. A standalone test calls `advance` 100,000 times with changing arguments. Its inputs are prepared outside timing.

The first builds and samples preceded Gravity edits. Twelve original LLVM runs per workload had median process medians of 2.4578, 0.2310 and 0.89135 ms for calls, 120 and 512 actors. Three ordinary C11 runs per workload gave 2.46655, 0.22915 and 0.8902 ms. These are separate pre-change checks. Timed comparisons below rerun A in every block. The ordinary post-change control matched the earlier ordinary generated C and the executable code sections in both linked programs.

## Paired timing

Change is elapsed time relative to the left-hand reference in each paired block. Negative values mean less time. The table gives the median of 24 paired changes. Each interval uses 20,000 paired block resamples, pseudorandom seed 98 and the 2.5th and 97.5th percentiles. Intervals describe individual comparisons without a multiple-testing adjustment.

| Workload | Comparison | Median difference (µs) | Median change | 95% interval | p95 change | p95 interval |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 100k calls | B vs A | −1136.80 | −45.82% | −46.36 to −45.15% | −45.78% | −50.33 to −36.14% |
| | C vs A | −1137.20 | −46.18% | −46.38 to −45.65% | −44.14% | −48.43 to −37.13% |
| | C vs B | −2.05 | −0.15% | −1.41 to +0.96% | +0.50% | −1.68 to +3.48% |
| 120 actors | B vs A | −3.55 | −1.55% | −3.48 to +0.28% | +0.72% | −3.83 to +6.17% |
| | C vs A | −3.18 | −1.28% | −1.89 to −0.12% | −1.08% | −2.10 to +1.45% |
| | C vs B | +1.50 | +0.63% | −1.15 to +1.80% | −2.10% | −5.45 to +3.08% |
| 512 actors | B vs A | −24.78 | −2.73% | −3.71 to −1.27% | −1.82% | −4.81 to +0.59% |
| | C vs A | −14.65 | −1.65% | −4.46 to +0.63% | −1.33% | −4.43 to +1.23% |
| | C vs B | +8.90 | +0.98% | −1.58 to +1.98% | +1.99% | −2.24 to +3.79% |

Each cell below shows the median of process medians and the median of process p95s in milliseconds. These columns summarize each build independently. Dividing the columns can give a different direction from the paired measurement.

| Workload | A previous LLVM | B typed C11 | C scalar LLVM |
| --- | ---: | ---: | ---: |
| 100k calls | 2.46550 / 3.25385 | 1.34073 / 1.44435 | 1.33683 / 1.66110 |
| 120 actors | 0.24195 / 0.37090 | 0.24320 / 0.39825 | 0.24373 / 0.38875 |
| 512 actors | 0.94520 / 1.30180 | 0.91743 / 1.25690 | 0.89768 / 1.24295 |

### Repeatability

A first campaign ran all six orders twice per workload. After seeing the 512-actor result we repeated the entire campaign with block and within-block order reversed. The combined figures are follow-up estimates on the same binaries. A small change that shifts direction across campaigns merits caution.

| Workload | First B/A | Repeat B/A | First C/A | Repeat C/A |
| --- | ---: | ---: | ---: | ---: |
| 100k calls | −46.01% | −45.70% | −46.18% | −46.12% |
| 120 actors | −1.16% | −2.82% | −1.06% | −1.28% |
| 512 actors | −2.73% | −2.86% | −2.69% | +0.68% |

At 512 actors the first LLVM interval was −4.71 to −1.48%, the second −7.20 to +3.66%. At 120 actors the first LLVM interval crossed zero. Neither world size showed a conclusive p95 change across both series. These are CPU updates without rendering. The fixed gameplay fixture exercises a true hit condition. Independent export tests exercise the false cases.

The separate [098 integer workload](../../Benchmarks/AdaScriptTypedIR/workload.ada) ran with the archived 098 LLVM and current LLVM, alternating order for 12 paired blocks. Calls changed −1.21% (−2.18 to −0.05%), 120 actors −1.90% (−3.91 to +1.31%), and 512 actors +1.31% (−0.77 to +2.54%). Neither world difference is conclusive. The additional control uses seed 100 for resampling.

## Build cost and evidence

Windows 11 x86-64, High performance, Swift 6.3.1, Clang 21.1.6 targeting MSVC, O2, DLL runtime, separate object files and no LTO. All runs used the same archived 097 release world driver and prepared sources. The ordinary C output is compiled separately because the ordinary archive command requests unsupported PIC on this host. Scalar compilation disables fast math and contraction. The movement rule compiles to the same conversion, multiply and add instructions in B and C. Boolean code differs in how the result is extended.

Median build times from three executions for each frame archive were 697 ms for the old ordinary build, 674 ms for the new ordinary control, 799 ms for A, 801 ms for B and 791 ms for C. These unpaired times exclude Swift linking. The frame archive executable sections total 27,927 bytes for both ordinary builds, 28,103 for A, 28,373 for B and 28,374 for C.

The two main campaigns comprise 216 processes with 7,200 timed batches and 144,000 timed updates. Each process had 12 warm-up batches and 100 measured batches or 120 warm-up frames and 1,000 measured frames. All traces including warm-ups match within each workload. Game checks include scores, visits and zero live bytes, reserved bytes and roots after teardown.

[Replay instructions](../../Benchmarks/AdaScriptTypedIR/README.md) and [block statistics](results.json) accompany this report. For the repeat, reverse the first campaign's 12 orders and reverse each order string. Concatenate the series for 24 draws per bootstrap sample. The local archive `.build-tools/llvm100/samples.zip` contains raw CSVs, measurements, manifests, workload and generated modules. Retained binaries and compiler inputs are under `.build-tools/llvm100/main` and `.build-tools/llvm100/integer`.
