# Typed AdaScript AOT measurements

**Recommendation.** Keep the ordinary C11 export. Integer specialization reduced time in an isolated call test. Generating LLVM IR directly yielded the same machine instructions as typed C11. Neither path demonstrated a speedup for the whole scheduled update. At 120 actors we saw a possible small regression.

## What ran

On Windows x86-64 with Clang 21.1.6, Swift 6.3.1 and the High performance power plan, [A was frozen first](baseline.md). A uses ordinary Gravity. B generates scalar C11. C generates scalar LLVM IR directly. In B and C only `damage` and `adjusted` qualified. The scheduled update calls `damage` once per actor via its checked wrapper. The standalone driver calls the export 100,000 times. All three builds use O2. B and C have the same separate-object call boundary and no LTO. The host checks component fields, ticks and totals outside the measured interval. The [runner](../../Benchmarks/AdaScriptTypedIR/README.md) describes the workload and replay.

The post-change default generated identical C for both gameplay modules. Its linked code sections match the old ones. B and C also match each other, from module text and relocations through the linked executables. The complete `.text` SHA-256 digests are below.

| Pair | Standalone calls | Game |
| --- | --- | --- |
| A and default | `cf79534b0fa5c1d4df9982fd6d3d23bc35a2e7e497ff19be94b1ae76e16bb020` | `05ae1cacb5a747cbd7f0d46c65cd36da26098ce7e37e654d1a05df0499140e65` |
| B and C | `69fbd6b88d80de0261d1e87d83023faf419e6175d12307cbc033797aa9871a7f` | `4874fc48f84878c987a367b2fa0a337f6519dc7a79e964bf29b4b2ed3ea0d20f` |

Both scalar versions of damage compiled to `mov rax, rcx`, `sub rax, rdx`, `ret`. Both archives have 23,159 bytes of executable code per module, 176 bytes more than A. Median build times for the frame module were 818 ms (A), 658 ms (post-change ordinary), 823 ms (B), and 728 ms (C). These three-build medians include the archive tool and exclude Swift linking. The old Windows export used a separate C compile and archive command to avoid an unsupported PIC flag. The build sequences were unpaired and variable. No build-speed conclusion follows.

## Campaigns and checks

The initial balanced campaign ran all six orders twice for each workload. An unrelated local file search overlapped part of that series. After observing the small 120-actor slowdown, we repeated the complete comparison with both the block and within-block order reversed, without concurrent checks. These are separate runs of the same binaries. Keep both series visible. The second series and combined summary are follow-up analyses.

Each series has 108 processes. Combined, 72 standalone processes ran 112 samples each and 144 game processes ran 1,120 updates each. The 216 processes include 7,200 timed call batches and 144,000 timed updates, plus warm-ups. All 169,344 observations matched their workload checks. The non-timing trace matched across variants and campaigns for each workload. All game runs ended with zero live and reserved region bytes and zero roots. The original 36 baseline processes and six default checks are separate.

Each process supplies one median and one p95. Within each block, compute the time change relative to the reference in that same block. Negative means less time. Combine those paired changes by their median. Confidence intervals are the 2.5th and 97.5th percentiles of 20,000 paired block resamples with seed 98. A ratio of the separate columns of medians can even have the opposite sign. Each interval describes its comparison only, without a multiple-testing adjustment.

| Workload | First B/A | Repeat B/A | First C/A | Repeat C/A | First C/B | Repeat C/B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 100k calls | −42.85% | −23.94% | −45.92% | −33.33% | −0.43% | −0.88% |
| 120 actors | +1.70% | +5.34% | +4.05% | +3.32% | +3.57% | −7.39% |
| 512 actors | −1.36% | +0.69% | −2.89% | +3.48% | −0.67% | +19.27% |

The initial C/A interval at 120 actors was +0.91% to +7.48%. The repeat interval included zero (−12.38% to +22.46%). On the repeat, C/B at 512 actors was +19.27% with an interval of +5.19% to +35.32% even though the linked machine code matched. That discrepancy, the broad ranges and the change in sign across campaigns limit the precision of small effects.

## Combined measurements

Each cell gives the median of process medians and the median of process p95s in milliseconds. Values in parentheses are the fastest and slowest process medians.

| Workload | A ordinary | B typed C11 | C typed LLVM |
| --- | ---: | ---: | ---: |
| 100k calls | 1.1527 / 1.3058 (1.0378–1.3246) | 0.8230 / 1.1074 (0.5521–1.1445) | 0.5807 / 1.0750 (0.5505–1.1570) |
| 120 actors | 0.2718 / 0.4493 (0.2117–0.4061) | 0.2661 / 0.4539 (0.2168–0.4267) | 0.2644 / 0.4504 (0.2177–0.4104) |
| 512 actors | 1.0154 / 1.6364 (0.8265–1.4429) | 0.9406 / 1.6253 (0.8423–1.3003) | 1.0144 / 1.6505 (0.8352–1.5982) |

Paired differences below use all 24 blocks. The last column gives the paired percentage change in the p95. See the [complete results](results.json) for absolute p95 changes, all intervals, block statistics and the raw archive location.

| Workload | Change | Median Δ in µs | Median Δ | 95% interval | p95 Δ |
| --- | --- | ---: | ---: | ---: | ---: |
| 100k calls | B vs A | −356.65 | −29.77% | −43.24 to −20.85% | −14.86% |
| | C vs A | −491.48 | −45.88% | −47.66 to −20.70% | −18.96% |
| | C vs B | −3.95 | −0.64% | −11.16 to +0.12% | −0.18% |
| 120 actors | B vs A | +8.08 | +3.40% | −3.79 to +7.61% | +0.01% |
| | C vs A | +7.75 | +3.39% | +0.45 to +8.66% | −0.20% |
| | C vs B | −6.83 | −2.68% | −5.94 to +6.92% | −1.40% |
| 512 actors | B vs A | −3.13 | −0.37% | −6.03 to +2.10% | −0.96% |
| | C vs A | +16.10 | +1.46% | −5.61 to +4.78% | +0.32% |
| | C vs B | +43.03 | +4.74% | −2.30 to +19.02% | +0.83% |

As a sensitivity check, average B and C within each block because their code matches, then compare that average with A. For 100k calls the median change is −39.83% (−45.67 to −20.77%). For 120 actors it is +4.08% (−1.15 to +5.81%). For 512 actors it is −0.19% (−4.17 to +3.09%). The measured difference per isolated call is only a few nanoseconds. At one call per actor this saves little in a system that also performs queries, field access, temporary allocation and retirement. This test measures CPU world updates. It cannot establish an FPS change or the behavior of a larger LLVM backend.

Local raw samples, logs and frozen binaries live in `.build-tools/typed-ir098/`. The [toolchain check](toolchain-check.md) is a separate earlier control that round-tripped Clang IR.

## Archived evidence

After review, the experimental CLI changed how it passes the two generated streams to the build tool. Fresh ordinary, typed C11 and LLVM builds produced the same prepared sources, C modules, scalar files, selection reports and linked code sections as the measured builds. Nine further validation processes reproduced the original traces. Their times are excluded from both campaigns. New archive-build medians were 659 ms, 740 ms and 722 ms respectively. The data-only package `.build-tools/typed-ir098-results.zip` includes the checks, raw samples, reports and generated sources. Its SHA-256 is `2c5b5138a8cbb056ae39c67d67ab3d462cd36a7d2ea22cfaa4daa2d1988e4dcd`. Use the current compiler for new builds.

`.build-tools/typed-ir098-samples.zip` has SHA-256 `ff3eed8d3014d8b8dffbf3f18b544f8f9a185034d74557e8a415c729fc642346`. It includes the original driver, compiler inputs, binaries, build manifests, both campaigns, the separate control, baseline and the per-process raw CSV and trace digests in `total.json`. The archive requires the matching installed toolchain and Swift world dependencies. The repository JSON carries the measured summaries and block values. The shared imports in the development driver now restore the Python search path. All 12 original driver functions were checked structurally against the archived source. The raw comparison used one unchanged driver throughout.
