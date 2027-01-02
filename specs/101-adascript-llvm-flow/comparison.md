# Control flow experiment on Windows x64

The new LLVM build spent 76.86% less time per batch of 100,000 calls than frozen LLVM. Most of the gain came from typed control flow and direct calls. Inlining saved a further 7.23% relative to the new LLVM build with inlining disabled. The new archive added 1,010 bytes of code relative to A.

For the scheduled update, C/A median changes were −1.38% and −2.07%. Both intervals include zero. At 512 actors p95 fell by 2.39% in the main campaign. The primary data do not establish an overall median advantage for LLVM over typed C11. The main and secondary series use the same timed work but different scheduling constraints.

The scalar regression control illustrates the noise floor. The old and new straight-line hosts have byte-identical linked executable text in both tests. Even so, a 6.44% apparent median gap occurred in the isolated calls. This gap cannot be credited to code generation. Treat small shifts cautiously even when a single interval excludes zero.

## Build and coverage

A is the frozen 100 LLVM compiler. B enables typed branches, loops and calls with inlining disabled. C uses the new LLVM compiler with automatic inlining. D uses the new typed C11 compiler with the same automatic policy. Ordinary C11 remains the default. It served as a separate correctness control.

The workload has twelve functions. A selects four arithmetic functions. B, C and D add `stepValue`, `advanceTicks` and `sumUntil`. The update method and four prelude functions remain generic. The timed loop calls `stepValue` from `advanceTicks`. The range function is exercised separately.

In both frame and chunks archives, `llvm-objdump -dr` shows a relocation from scalar 9 to scalar 8 only in B. C and D retain the independently callable helper and logical entry and exit checks. A has no typed body for either function. Ordinary generated C and linked executable text match the frozen ordinary control.

| Build | Selected | Median archive build, s | Archive .text, bytes |
| --- | --- | --- | --- |
| ordinary | 0/12 | 0.823 | 32103 |
| control | 0/12 | 1.395 | 32103 |
| A | 4/12 | 1.282 | 32550 |
| B | 7/12 | 0.974 | 33512 |
| C | 7/12 | 1.020 | 33560 |
| D | 7/12 | 0.995 | 33585 |

Build time is the median of three frame archive commands including compiler invocation, generation, Clang and archiving. It excludes building Gravity, preparing sources and linking the host. These small build samples ran in different sessions and are descriptive only. Text sums the archive code sections before linking.

## Paired runtime measurements

Each cell gives the median of process medians and the median of process p95s in milliseconds. One world observation is one scheduled CPU update. One call observation is a batch.

| Workload | A · old LLVM | B · LLVM off | C · LLVM auto | D · typed C11 auto |
| --- | --- | --- | --- | --- |
| 100,000 calls | 12.714750 / 14.383850 | 3.242225 / 3.594950 | 3.102425 / 3.338250 | 3.017325 / 3.315300 |
| 120 actors | 0.423775 / 0.532250 | 0.404425 / 0.514450 | 0.413375 / 0.522100 | 0.426250 / 0.530400 |
| 512 actors | 1.519350 / 1.916550 | 1.574925 / 1.907250 | 1.499300 / 1.894550 | 1.540050 / 1.878300 |

Time changes below use the denominator named after the slash. Negative means less time. Values are medians of within-block differences and within-block percentages. The bracketed interval is a paired percentile 95% bootstrap interval for the percentage. An interval containing zero leaves the direction unresolved.

| Workload | Comparison | Median change | p95 change |
| --- | --- | --- | --- |
| 100,000 calls | B/A · typed flow | -9615.150 µs, -75.35% [-76.37, -73.95] | -10810.650 µs, -75.08% [-75.75, -74.77] |
| 100,000 calls | C/B · inline | -243.650 µs, -7.23% [-10.47, -1.98] | -249.050 µs, -6.53% [-8.26, -5.05] |
| 100,000 calls | C/A · total | -9910.675 µs, -76.86% [-77.53, -75.81] | -11101.000 µs, -76.70% [-77.13, -75.82] |
| 100,000 calls | C/D · LLVM vs C11 | +29.400 µs, +0.89% [-2.32, +8.14] · inconclusive | +23.150 µs, +0.67% [-1.86, +1.96] · inconclusive |
| 120 actors | B/A · typed flow | -6.025 µs, -1.32% [-3.99, +2.04] · inconclusive | -17.100 µs, -2.87% [-5.91, -0.94] |
| 120 actors | C/B · inline | +8.375 µs, +2.16% [-0.49, +6.95] · inconclusive | +11.450 µs, +2.33% [-0.61, +9.53] · inconclusive |
| 120 actors | C/A · total | -6.050 µs, -1.38% [-3.12, +1.89] · inconclusive | -6.400 µs, -1.23% [-3.83, +2.71] · inconclusive |
| 120 actors | C/D · LLVM vs C11 | -0.200 µs, -0.04% [-3.05, +2.27] · inconclusive | -3.350 µs, -0.67% [-2.84, +1.27] · inconclusive |
| 512 actors | B/A · typed flow | -0.425 µs, -0.08% [-4.31, +3.14] · inconclusive | -56.800 µs, -2.28% [-5.99, -0.95] |
| 512 actors | C/B · inline | -21.625 µs, -1.27% [-3.79, +2.16] · inconclusive | -20.950 µs, -1.12% [-4.39, +4.24] · inconclusive |
| 512 actors | C/A · total | -35.475 µs, -2.07% [-6.68, +0.46] · inconclusive | -45.650 µs, -2.39% [-5.72, -0.33] |
| 512 actors | C/D · LLVM vs C11 | +0.375 µs, +0.03% [-2.43, +5.53] · inconclusive | +8.600 µs, +0.47% [-2.93, +3.06] · inconclusive |

## Straight-line regression control

The previous scalar workload, with its separate arithmetic export and world, ran in twelve paired blocks alternating AC and CA. Treat this as a check for collateral change, separate from the loop workload.

| Workload | A median / p95, ms | C median / p95, ms | C/A median change | C/A p95 change |
| --- | --- | --- | --- | --- |
| 100,000 calls | 2.282450 / 2.670500 | 1.801150 / 2.608100 | -136.525 µs, -6.44% [-20.19, -4.74] | -69.350 µs, -2.45% [-4.41, -0.70] |
| 120 actors | 0.300900 / 0.481700 | 0.280500 / 0.451950 | -6.350 µs, -1.59% [-6.85, +4.93] · inconclusive | -1.450 µs, -0.29% [-8.09, +3.16] · inconclusive |
| 512 actors | 1.142150 / 1.717650 | 1.088475 / 1.703100 | +5.875 µs, +0.98% [-13.60, +6.46] · inconclusive | -15.450 µs, -0.89% [-8.56, +1.97] · inconclusive |

## Protocol and limits

Before editing Gravity, six processes per case and variant established the following baseline. The paired campaign reused those preserved binaries. Its comparisons account for time drift better than subtracting measurements taken in separate phases.

| Baseline median, ms | Ordinary before | A before |
| --- | --- | --- |
| 100,000 calls | 10.370450 | 11.906700 |
| 120 actors | 0.380975 | 0.359200 |
| 512 actors | 1.297300 | 1.314100 |

- Windows 11 build 26300, AMD64 family 25 model 97 stepping 2, High performance, Swift 6.3.1 release, Clang 21.1.6 targeting x86_64 Windows MSVC, Python 3.12. Native archives use -O2 and typed companions use -ffp-contract=off. C uses C11, dynamic MSVC runtime, -Wall -Wextra -Werror. The release world is linked from the same 097 host objects. No VM, GPU or rendering time is included.
- The [runner](../../Benchmarks/AdaScriptTypedIR/README.md) shuffles every permutation once with seed 101. Each configuration appears six times per position and each ordered adjacent pair occurs six times. The three workloads run in separate processes within each block. This gives 288 main processes, 9,600 measured batches and 192,000 timed updates. The scalar regression adds 72 processes.
- Each process warms up for 12 batches or 120 updates, then records 100 batches or 1,000 updates with QueryPerformanceCounter or Swift ContinuousClock. The call input changes through zero to eight ticks. Actors cycle through 0, 1, 2 and 8 ticks. A first-tick bonus exercises both branches. The world removes it to keep the independent score unchanged. ECS reads, writes, frame lists, temporary objects and teardown stay in the update.
- The runner checks manifests, prepared source, counters, scores, context and matching non-time traces including warm-ups. Each world reports 1,120 retired frames and no remaining live or reserved region bytes or roots. An untimed host also checks each of the 100,000 input pairs on each archive. See [verification](verification.md).
- Process p95 uses nearest rank. Each interval resamples whole paired process differences 20,000 times and takes the median, seed 101. C/D is calculated directly from D then C using the original blocks. It is not the negation of D/C. No multiple-comparison adjustment was made. These are local results for this CPU and workload.
- [Results and per-process summaries](results.json) use first key as denominator. The local raw archive is `.build-tools/llvm101/samples.zip`. Reproducible compiler snapshots, manifests and binaries remain in `.build-tools/llvm101/trial/` on the measuring host.


## Secondary run with fixed processor affinity

The main run showed large differences between successive processes even for the same binary. To test sensitivity to scheduling, a second campaign used Windows logical processor 6. The runner checked inheritance in a child process (mask 64). It reversed both block order and order inside each block. This preserves the same balance. Executables, prepared inputs, measurement lengths and checks were unchanged. This additional check was chosen after seeing dispersion in the first run. It is not a replacement for the main result and it constrains any parallel work in the process.

Run the included `pin-replay.py` from the repository root with the trial and world directories as its two arguments after the primary comparison. The raw archive includes all 288 further process traces. The original `pin.py` kept all pairwise changes but replaced the four unpaired summary medians and p95s with the C/D subset in its final JSON. The published table and report JSON recover all four directly from the raw process blocks. The replay script preserves all four summaries.

| Workload | A · old LLVM | B · LLVM off | C · LLVM auto | D · typed C11 auto |
| --- | --- | --- | --- | --- |
| 100,000 calls | 13.281750 / 15.203500 | 3.461175 / 3.760300 | 3.154400 / 3.536150 | 3.092125 / 3.397900 |
| 120 actors | 0.391500 / 0.468100 | 0.392225 / 0.462150 | 0.383000 / 0.445200 | 0.360600 / 0.443100 |
| 512 actors | 1.444775 / 1.777000 | 1.538075 / 1.764750 | 1.481900 / 1.724250 | 1.569575 / 1.771500 |

| Workload | Comparison | Median change | p95 change |
| --- | --- | --- | --- |
| 100,000 calls | B/A · typed flow | -9963.375 µs, -74.44% [-75.92, -71.76] | -11454.050 µs, -77.08% [-81.81, -74.62] |
| 100,000 calls | C/B · inline | -298.725 µs, -8.42% [-14.61, -7.59] | -297.100 µs, -8.82% [-15.81, +1.50] · inconclusive |
| 100,000 calls | C/A · total | -10492.850 µs, -77.21% [-78.86, -75.39] | -12137.450 µs, -79.39% [-82.34, -76.29] |
| 100,000 calls | C/D · LLVM vs C11 | -3.975 µs, -0.17% [-2.68, +1.94] · inconclusive | +180.200 µs, +5.52% [-8.79, +12.45] · inconclusive |
| 120 actors | B/A · typed flow | -7.125 µs, -2.24% [-3.77, -0.10] | +7.000 µs, +1.49% [-3.32, +4.09] · inconclusive |
| 120 actors | C/B · inline | -4.700 µs, -1.15% [-4.85, +0.89] · inconclusive | -7.100 µs, -1.57% [-4.69, +1.84] · inconclusive |
| 120 actors | C/A · total | -7.550 µs, -2.26% [-5.55, -1.03] | -13.850 µs, -3.00% [-8.32, +2.79] · inconclusive |
| 120 actors | C/D · LLVM vs C11 | +1.200 µs, +0.56% [-1.42, +7.40] · inconclusive | +4.950 µs, +1.09% [-3.41, +3.91] · inconclusive |
| 512 actors | B/A · typed flow | -26.275 µs, -1.95% [-4.38, +1.38] · inconclusive | -52.550 µs, -3.20% [-4.88, -0.31] |
| 512 actors | C/B · inline | +1.350 µs, +0.12% [-12.75, +3.38] · inconclusive | -5.600 µs, -0.54% [-3.34, +1.09] · inconclusive |
| 512 actors | C/A · total | -28.650 µs, -2.91% [-6.37, -1.01] | -66.900 µs, -4.74% [-7.67, -0.02] |
| 512 actors | C/D · LLVM vs C11 | -24.850 µs, -1.54% [-11.88, +0.10] · inconclusive | -11.050 µs, -0.61% [-7.21, +1.70] · inconclusive |

With affinity fixed, C/A reduced median batch time by 77.21%. The median world changes were −2.26% at 120 and −2.91% at 512, with both paired intervals below zero in this run. The 512-actor p95 improved in both campaigns. Both runs leave the incremental effect of inlining on world medians unresolved. Neither establishes a median speed advantage over typed C11. On 512 actors in this run the unpaired medians even reverse direction compared with the median paired change. Variability between processes is large relative to the frame effect. Use paired measurements from the deployment target for backend selection.
