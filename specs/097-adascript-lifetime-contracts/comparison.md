# AdaScript lifetime measurements on Windows

[Approved protocol](spec.md#benchmark-first-then-change-gravity) · [Frozen baseline](baseline.md) · [Reproduction commands](../../Benchmarks/AdaScriptLifetime/README.md) · [Per-process evidence and comparisons](results.json)

**Question.** How much does an unchanged game pay for upgrading, and what changes when a developer adds lifetime annotations?

**The first AOT slowdown did not recur.** At 100,000 fresh pairs the archived executable needed 4.2659 ms and the new annotated case needed 2.3756 ms, a repeatable 44.3% reduction. The unannotated new implementation was faster still at 1.8247 ms. The major win came from the underlying native changes. The extra 0.5509 ms for the scoped form relative to B did not exceed the original noise threshold. Records went from 3.7688 to 2.5151 ms, 33.3% lower. All three record blocks improved, but A0's 1.9343 ms spread exceeded the 1.2537 ms change.

**No repeatable AOT frame-time gain was established.** Every 120-actor block favored C over A. The median fell from 0.217325 to 0.208600 ms, saving 8.725 μs (4.0%). Relative to the new engine without markers the saving was 4.850 μs (2.3%). The 512-actor workload saved 82.700 μs (9.4%) compared with A and 38.625 μs (4.6%) compared with B. Five of six blocks favored C over A at 512 actors. The respective A0 noise thresholds were 174.2 and 226.0 μs. At 120 actors p95 fell from 0.37475 to 0.33725 ms and p99 from 0.45170 to 0.41660 ms. These are sample summaries. They do not establish an FPS improvement.

**The strongest gameplay result is bounded storage.** With 120 actors, native arena use after 1,120 updates fell from 10,752,032 to 28,776 B (99.73% less). This measures allocator usage. Process working set is reported separately. VM collections in the same interval fell from 60 to one. In the uninterrupted combined scenario, A and B ran out of native memory on update 6,990 under a 64 MiB cap. C finished 10,000 updates and 100 replacements with a final checksum of 275,376,240. All variants completed the VM stress case. C released every regional byte and root on both backends.

**There are costs.** VM object construction saved 53.7%, but the 120-actor VM update took 0.59125 ms versus 0.575775 ms (+2.7%, inconclusive). The combined VM update rose 8.3% (inconclusive). In the scenario with regular replacements, VM update time rose from 0.510075 to 0.591800 ms, a repeatable 16.0% regression. The separate scene installation timer did not establish a regression. The tiny AOT scene cache occupied 4,152 B instead of 128 B. Its median update was 38.2% slower, with three C processes near 0.20 ms and three near 0.35 ms. This missed the prespecified threshold. A scene marker has a measurable storage overhead even when the cache is small.

All 504 final processes, 349,032 observations and 1,325 archived file hashes passed verification. The [machine-readable results](results.json) retain 2,618 metric comparisons. The earlier failed performance experiment and both raw archives are identified below.

## What the numbers mean

- A0 was measured and sealed before changing production code. A replays that exact binary. B runs the new implementation on the same legacy inputs. C opts into one change at a time, then combines them. The program and unannotated controls are included in each variant.
- Lower times are better. Each cell reports the median of process medians. A positive percentage means time saved. The change in milliseconds is new minus old. The comparison qualifies as repeatable only when every matched block changes in the same direction and the absolute change exceeds both A0's full range and the absolute shift from A0 to A. An inconclusive result can include a large apparent difference.
- The standalone measurements cover three fresh processes with five warmups and 51 timed invocations per process. Each gameplay case has six processes with 120 warmup and 1,000 measured ECS updates each. The combined stress and continuous capacity runs test completion under a fixed cap. They have one process each. There is no speed comparison over unequal work.
- Setup, compilation, checksum validation and scene installation are outside frame timing. The timed step includes frame cleanup. The replacement interval includes outgoing scene retirement. The seed, groups, simulated fixed-step sequence, invocation counts and oracle are shared. The VM diagnostic allocation passes are separate from steady timing.
- The old native implementation calls the combined calculation directly. It has no closure path to match. The new native callback and combined example show executed behavior. We omit native A→C and B→C percentages for these cases.

## Paired timings

Milliseconds per invocation or per update. Each change cell shows Δms / % saved. **Bold** results meet both repeatability tests. A question mark flags an inconclusive result. A dash indicates missing or non-comparable work. A0 to A is the drift used in the test.

| Runtime | Work | A0 | A | B | C | A0 → A | A → B | B → C | A → C |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VM | Two callbacks | 2.07350 | 1.69680 | 1.74440 | 1.73860 | -0.37670 / +18.2% ? | +0.04760 / -2.8% ? | -0.00580 / +0.3% ? | +0.04180 / -2.5% ? |
| VM | Direct control | 0.97420 | 0.70270 | 0.70970 | 0.70680 | -0.27150 / +27.9% ? | +0.00700 / -1.0% ? | -0.00290 / +0.4% ? | +0.00410 / -0.6% ? |
| VM | Fresh pair | 24.21630 | 19.46290 | 19.39210 | 15.51320 | -4.75340 / +19.6% ? | -0.07080 / +0.4% ? | -3.87890 / +20.0% ? | -3.94970 / +20.3% ? |
| VM | Read helper | 21.25300 | 17.00790 | 17.23000 | 17.12780 | -4.24510 / +20.0% ? | +0.22210 / -1.3% ? | -0.10220 / +0.6% ? | +0.11990 / -0.7% ? |
| VM | Data record | 42.64500 | 35.43860 | 35.70740 | 16.41650 | -7.20640 / +16.9% ? | +0.26880 / -0.8% ? | **-19.29090 / +54.0%** | **-19.02210 / +53.7%** |
| VM | Reused pair | 9.90290 | 9.20300 | 9.16490 | 9.02640 | -0.69990 / +7.1% ? | -0.03810 / +0.4% ? | -0.13850 / +1.5% ? | -0.17660 / +1.9% ? |
| VM | Scalar loop | 1.77570 | 1.68340 | 1.65610 | 1.64000 | -0.09230 / +5.2% ? | -0.02730 / +1.6% ? | -0.01610 / +1.0% ? | -0.04340 / +2.6% ? |
| VM | Unused callback | 1.68500 | 1.15330 | 1.22170 | 1.18800 | -0.53170 / +31.6% ? | +0.06840 / -5.9% ? | -0.03370 / +2.8% ? | +0.03470 / -3.0% ? |
| VM | 512 actors | 2.74662 | 2.38667 | 2.39080 | 2.40727 | -0.35995 / +13.1% ? | +0.00413 / -0.2% ? | +0.01647 / -0.7% ? | +0.02060 / -0.9% ? |
| VM | Combined, 120 actors | 0.70483 | 0.61847 | 0.62430 | 0.66955 | -0.08635 / +12.3% ? | +0.00583 / -0.9% ? | +0.04525 / -7.2% ? | +0.05108 / -8.3% ? |
| VM | Frame, 120 actors | 0.74128 | 0.57577 | 0.57500 | 0.59125 | -0.16550 / +22.3% ? | -0.00077 / +0.1% ? | +0.01625 / -2.8% ? | +0.01548 / -2.7% ? |
| VM | Ordinary gameplay | 0.55512 | 0.50220 | 0.49695 | 0.49917 | -0.05292 / +9.5% ? | -0.00525 / +1.0% ? | +0.00222 / -0.4% ? | -0.00302 / +0.6% ? |
| VM | 512 reads | 2.33617 | 2.08522 | 2.05512 | 2.23812 | -0.25095 / +10.7% ? | -0.03010 / +1.4% ? | +0.18300 / -8.9% ? | +0.15290 / -7.3% ? |
| VM | Reused buffer | 0.60540 | 0.53255 | 0.52745 | 0.52882 | -0.07285 / +12.0% ? | -0.00510 / +1.0% ? | +0.00138 / -0.3% ? | -0.00372 / +0.7% ? |
| VM | Scene cache | 0.56565 | 0.51880 | 0.50800 | 0.58797 | -0.04685 / +8.3% ? | -0.01080 / +2.1% ? | +0.07997 / -15.7% ? | +0.06917 / -13.3% ? |
| VM | Frames with swaps | 0.56123 | 0.51007 | 0.51055 | 0.59180 | -0.05115 / +9.1% ? | +0.00048 / -0.1% ? | **+0.08125 / -15.9%** | **+0.08173 / -16.0%** |
| AOT | Two callbacks | — | — | — | 0.21070 | — | — | — | — |
| AOT | Direct control | 0.48340 | 0.48950 | 0.22690 | 0.22730 | +0.00610 / -1.3% ? | **-0.26260 / +53.6%** | +0.00040 / -0.2% ? | **-0.26220 / +53.6%** |
| AOT | Fresh pair | 5.08270 | 4.26590 | 1.82470 | 2.37560 | -0.81680 / +16.1% ? | **-2.44120 / +57.2%** | +0.55090 / -30.2% ? | **-1.89030 / +44.3%** |
| AOT | Read helper | 5.31880 | 4.85940 | 4.09330 | 3.92360 | -0.45940 / +8.6% ? | -0.76610 / +15.8% ? | -0.16970 / +4.1% ? | **-0.93580 / +19.3%** |
| AOT | Data record | 4.63940 | 3.76880 | 2.81320 | 2.51510 | -0.87060 / +18.8% ? | -0.95560 / +25.4% ? | -0.29810 / +10.6% ? | -1.25370 / +33.3% ? |
| AOT | Reused pair | 3.31910 | 2.55310 | 0.93350 | 1.13570 | -0.76600 / +23.1% ? | -1.61960 / +63.4% ? | +0.20220 / -21.7% ? | -1.41740 / +55.5% ? |
| AOT | Scalar loop | 2.68870 | 2.41170 | 0.43650 | 0.43650 | -0.27700 / +10.3% ? | **-1.97520 / +81.9%** | 0.00000 / 0.0% ? | **-1.97520 / +81.9%** |
| AOT | Unused callback | — | — | — | 0.05280 | — | — | — | — |
| AOT | 512 actors | 0.96853 | 0.88195 | 0.83787 | 0.79925 | -0.08658 / +8.9% ? | -0.04408 / +5.0% ? | -0.03862 / +4.6% ? | -0.08270 / +9.4% ? |
| AOT | Combined, 120 actors | 0.28650 | 0.22510 | 0.21760 | 0.22155 | -0.06140 / +21.4% ? | -0.00750 / +3.3% ? | — | — |
| AOT | Frame, 120 actors | 0.26703 | 0.21732 | 0.21345 | 0.20860 | -0.04970 / +18.6% ? | -0.00387 / +1.8% ? | -0.00485 / +2.3% ? | -0.00872 / +4.0% ? |
| AOT | Ordinary gameplay | 0.22698 | 0.19853 | 0.19555 | 0.19410 | -0.02845 / +12.5% ? | -0.00298 / +1.5% ? | -0.00145 / +0.7% ? | -0.00443 / +2.2% ? |
| AOT | 512 reads | 0.90840 | 0.78880 | 0.75623 | 0.76138 | -0.11960 / +13.2% ? | -0.03257 / +4.1% ? | +0.00515 / -0.7% ? | -0.02742 / +3.5% ? |
| AOT | Reused buffer | 0.23967 | 0.20495 | 0.19825 | 0.19705 | -0.03472 / +14.5% ? | -0.00670 / +3.3% ? | -0.00120 / +0.6% ? | -0.00790 / +3.9% ? |
| AOT | Scene cache | 0.23273 | 0.20053 | 0.19655 | 0.27710 | -0.03220 / +13.8% ? | -0.00398 / +2.0% ? | +0.08055 / -41.0% ? | +0.07658 / -38.2% ? |
| AOT | Frames with swaps | 0.24207 | 0.20498 | 0.20050 | 0.20653 | -0.03710 / +15.3% ? | -0.00448 / +2.2% ? | +0.00603 / -3.0% ? | +0.00155 / -0.8% ? |

### Per-process spread and tails

Min and max bracket process medians. p95, p99 and typical worst are medians of the corresponding per-process statistics. Maximum is the single slowest sample in any process, including frame retirement. Startup is separate. Working set columns give the median peak and post-teardown sizes in MiB. All times are in milliseconds.

| Runtime | Work | Run | Min | Median | Max | p95 | p99 | Typical worst | Maximum | Startup | Peak MiB | After MiB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VM | Two callbacks | A0 | 1.80740 | 2.07350 | 2.10560 | 3.05040 | 3.26810 | 3.26810 | 3.72230 | 0.683 | 5.20 | 4.54 |
| VM | Two callbacks | A | 1.69030 | 1.69680 | 1.71450 | 1.85840 | 1.97170 | 1.97170 | 2.40800 | 0.593 | 5.21 | 4.54 |
| VM | Two callbacks | B | 1.71510 | 1.74440 | 1.75460 | 1.84080 | 1.95290 | 1.95290 | 2.21140 | 0.537 | 5.18 | 4.44 |
| VM | Two callbacks | C | 1.70820 | 1.73860 | 2.07250 | 2.27440 | 2.45800 | 2.45800 | 2.83930 | 0.558 | 5.21 | 4.54 |
| VM | Direct control | A0 | 0.74470 | 0.97420 | 1.02150 | 1.05030 | 1.09710 | 1.09710 | 1.37260 | 0.728 | 4.62 | 4.41 |
| VM | Direct control | A | 0.69570 | 0.70270 | 0.70440 | 0.80820 | 0.98280 | 0.98280 | 1.13440 | 0.585 | 4.63 | 4.43 |
| VM | Direct control | B | 0.70530 | 0.70970 | 0.71540 | 0.76930 | 0.95480 | 0.95480 | 1.02130 | 0.636 | 4.66 | 4.44 |
| VM | Direct control | C | 0.70580 | 0.70680 | 0.73880 | 0.84300 | 0.91690 | 0.91690 | 1.08880 | 0.632 | 4.66 | 4.43 |
| VM | Fresh pair | A0 | 21.37580 | 24.21630 | 29.32260 | 30.18030 | 30.75490 | 30.75490 | 35.98000 | 0.681 | 5.86 | 4.65 |
| VM | Fresh pair | A | 19.10830 | 19.46290 | 19.46460 | 24.36150 | 26.13680 | 26.13680 | 29.36250 | 0.517 | 5.86 | 4.67 |
| VM | Fresh pair | B | 18.91930 | 19.39210 | 19.46240 | 23.62220 | 27.08010 | 27.08010 | 29.48590 | 0.514 | 5.88 | 4.67 |
| VM | Fresh pair | C | 15.46770 | 15.51320 | 15.58170 | 20.47790 | 21.09370 | 21.09370 | 21.78090 | 0.619 | 10.83 | 4.45 |
| VM | Read helper | A0 | 19.94970 | 21.25300 | 23.00200 | 24.98490 | 25.73480 | 25.73480 | 26.13640 | 0.758 | 4.63 | 4.43 |
| VM | Read helper | A | 16.89360 | 17.00790 | 18.19530 | 21.10040 | 23.79250 | 23.79250 | 25.10430 | 0.513 | 4.63 | 4.43 |
| VM | Read helper | B | 16.94940 | 17.23000 | 17.68710 | 20.64130 | 22.98280 | 22.98280 | 23.09170 | 0.531 | 4.65 | 4.44 |
| VM | Read helper | C | 16.76950 | 17.12780 | 17.92210 | 21.77680 | 23.04930 | 23.04930 | 23.89620 | 0.593 | 4.65 | 4.43 |
| VM | Data record | A0 | 41.30710 | 42.64500 | 50.04730 | 56.70250 | 60.20390 | 60.20390 | 64.48410 | 0.704 | 5.15 | 4.48 |
| VM | Data record | A | 35.14710 | 35.43860 | 35.77790 | 39.77840 | 41.94610 | 41.94610 | 47.81420 | 0.602 | 5.14 | 4.48 |
| VM | Data record | B | 35.41390 | 35.70740 | 35.71370 | 43.55070 | 45.16250 | 45.16250 | 46.09830 | 0.608 | 5.16 | 4.49 |
| VM | Data record | C | 16.40260 | 16.41650 | 16.46160 | 19.46230 | 20.89990 | 20.89990 | 21.72930 | 0.627 | 10.79 | 4.45 |
| VM | Reused pair | A0 | 9.60050 | 9.90290 | 9.91630 | 12.81920 | 13.58910 | 13.58910 | 13.68190 | 0.730 | 4.62 | 4.43 |
| VM | Reused pair | A | 9.08950 | 9.20300 | 9.37190 | 12.36870 | 12.70220 | 12.70220 | 12.70380 | 0.604 | 4.62 | 4.44 |
| VM | Reused pair | B | 9.01960 | 9.16490 | 10.67190 | 12.25080 | 12.38830 | 12.38830 | 13.72180 | 0.623 | 4.66 | 4.45 |
| VM | Reused pair | C | 9.01710 | 9.02640 | 9.15830 | 9.88730 | 11.64340 | 11.64340 | 13.10950 | 0.621 | 4.67 | 4.45 |
| VM | Scalar loop | A0 | 1.71910 | 1.77570 | 2.32190 | 2.45500 | 2.56170 | 2.56170 | 3.97350 | 0.554 | 4.61 | 4.41 |
| VM | Scalar loop | A | 1.66250 | 1.68340 | 1.69260 | 1.84770 | 2.16460 | 2.16460 | 2.43320 | 0.644 | 4.62 | 4.43 |
| VM | Scalar loop | B | 1.63590 | 1.65610 | 1.66030 | 2.17060 | 2.24790 | 2.24790 | 2.34420 | 0.688 | 4.65 | 4.44 |
| VM | Scalar loop | C | 1.63220 | 1.64000 | 1.64310 | 1.72700 | 1.99610 | 1.99610 | 2.07530 | 0.679 | 4.65 | 4.43 |
| VM | Unused callback | A0 | 1.55380 | 1.68500 | 1.87070 | 2.25530 | 2.57170 | 2.57170 | 2.62100 | 0.586 | 5.17 | 4.54 |
| VM | Unused callback | A | 1.15120 | 1.15330 | 1.16340 | 1.30720 | 1.90110 | 1.90110 | 2.03370 | 0.628 | 5.17 | 4.54 |
| VM | Unused callback | B | 1.21480 | 1.22170 | 1.24950 | 1.68490 | 1.93270 | 1.93270 | 2.07740 | 0.706 | 5.20 | 4.45 |
| VM | Unused callback | C | 1.18580 | 1.18800 | 1.21030 | 1.31320 | 1.39130 | 1.39130 | 1.92020 | 0.619 | 5.23 | 4.54 |
| VM | 512 actors | A0 | 2.62020 | 2.74662 | 3.12785 | 4.52715 | 5.01855 | 5.58995 | 7.51970 | 13.741 | 24.97 | 24.74 |
| VM | 512 actors | A | 2.36045 | 2.38667 | 2.43155 | 3.64290 | 4.24550 | 4.77720 | 5.11870 | 10.946 | 24.96 | 24.74 |
| VM | 512 actors | B | 2.35410 | 2.39080 | 2.42615 | 3.59645 | 4.10770 | 4.61835 | 4.76260 | 11.262 | 25.07 | 24.80 |
| VM | 512 actors | C | 2.37590 | 2.40727 | 2.41485 | 3.67870 | 4.24040 | 4.73635 | 5.38710 | 13.534 | 26.12 | 25.81 |
| VM | Combined, 120 actors | A0 | 0.66890 | 0.70483 | 0.94600 | 1.20195 | 1.47105 | 1.85990 | 1.96250 | 14.294 | 24.71 | 24.66 |
| VM | Combined, 120 actors | A | 0.61070 | 0.61847 | 0.62625 | 0.92570 | 1.14610 | 1.46005 | 1.59910 | 12.450 | 24.69 | 24.65 |
| VM | Combined, 120 actors | B | 0.61455 | 0.62430 | 0.64250 | 0.92340 | 1.10450 | 1.50355 | 1.60570 | 12.921 | 24.75 | 24.69 |
| VM | Combined, 120 actors | C | 0.66770 | 0.66955 | 0.69665 | 0.97655 | 1.15775 | 1.38815 | 1.55800 | 16.808 | 25.13 | 25.11 |
| VM | Frame, 120 actors | A0 | 0.62815 | 0.74128 | 0.94280 | 1.20035 | 1.66145 | 1.84915 | 2.34440 | 13.304 | 24.83 | 24.58 |
| VM | Frame, 120 actors | A | 0.56740 | 0.57577 | 0.58255 | 0.92180 | 1.11100 | 1.42855 | 1.73340 | 10.501 | 24.80 | 24.51 |
| VM | Frame, 120 actors | B | 0.56925 | 0.57500 | 0.60130 | 0.87305 | 1.04765 | 1.38195 | 1.58650 | 10.689 | 24.88 | 24.63 |
| VM | Frame, 120 actors | C | 0.58120 | 0.59125 | 0.60165 | 0.85315 | 1.05160 | 2.59280 | 2.82930 | 14.746 | 25.99 | 25.59 |
| VM | Ordinary gameplay | A0 | 0.53300 | 0.55512 | 0.59050 | 0.98900 | 1.07010 | 2.69470 | 4.04500 | 12.856 | 25.48 | 25.15 |
| VM | Ordinary gameplay | A | 0.49835 | 0.50220 | 0.52090 | 0.81530 | 0.94385 | 2.46170 | 3.23620 | 10.055 | 25.44 | 25.15 |
| VM | Ordinary gameplay | B | 0.49405 | 0.49695 | 0.50275 | 0.73355 | 0.87810 | 2.56985 | 3.83170 | 11.419 | 25.62 | 25.25 |
| VM | Ordinary gameplay | C | 0.49330 | 0.49917 | 0.50835 | 0.75520 | 0.91020 | 2.49690 | 3.74250 | 10.420 | 25.58 | 25.27 |
| VM | 512 reads | A0 | 2.22470 | 2.33617 | 2.72165 | 3.97760 | 4.16330 | 5.42510 | 7.10260 | 13.050 | 25.51 | 25.22 |
| VM | 512 reads | A | 2.07895 | 2.08522 | 2.09525 | 3.18320 | 3.64965 | 4.01965 | 5.23530 | 10.618 | 25.46 | 25.18 |
| VM | 512 reads | B | 2.04285 | 2.05512 | 2.08015 | 3.13605 | 3.62265 | 4.16895 | 4.30800 | 11.691 | 25.71 | 25.43 |
| VM | 512 reads | C | 2.22645 | 2.23812 | 2.27175 | 3.38445 | 3.96295 | 4.76315 | 5.94700 | 12.373 | 25.96 | 25.63 |
| VM | Reused buffer | A0 | 0.56895 | 0.60540 | 0.62455 | 1.04850 | 1.12115 | 3.02200 | 3.70690 | 13.942 | 25.42 | 25.16 |
| VM | Reused buffer | A | 0.52985 | 0.53255 | 0.54890 | 0.79780 | 0.94570 | 2.29865 | 3.47540 | 10.843 | 25.37 | 25.07 |
| VM | Reused buffer | B | 0.52580 | 0.52745 | 0.53590 | 0.77295 | 0.93565 | 2.30135 | 2.55170 | 10.689 | 25.57 | 25.22 |
| VM | Reused buffer | C | 0.52160 | 0.52882 | 0.53060 | 0.77895 | 0.91425 | 2.31840 | 3.32800 | 10.884 | 25.59 | 25.23 |
| VM | Scene cache | A0 | 0.55255 | 0.56565 | 0.64080 | 0.98110 | 1.08835 | 2.59670 | 3.68170 | 10.995 | 25.42 | 25.13 |
| VM | Scene cache | A | 0.51230 | 0.51880 | 0.53290 | 0.79160 | 0.93725 | 2.24415 | 2.71770 | 10.526 | 25.39 | 25.12 |
| VM | Scene cache | B | 0.50550 | 0.50800 | 0.51600 | 0.76770 | 0.93010 | 2.61350 | 2.68930 | 12.353 | 25.63 | 25.24 |
| VM | Scene cache | C | 0.58615 | 0.58797 | 0.60370 | 0.87020 | 1.02250 | 2.60435 | 3.62420 | 13.784 | 25.96 | 25.56 |
| VM | Frames with swaps | A0 | 0.54475 | 0.56123 | 0.60090 | 0.94300 | 1.04870 | 2.72450 | 3.67670 | 11.036 | 25.70 | 25.45 |
| VM | Frames with swaps | A | 0.50715 | 0.51007 | 0.51415 | 0.78220 | 0.93045 | 2.32595 | 3.46640 | 10.747 | 25.65 | 25.45 |
| VM | Frames with swaps | B | 0.50560 | 0.51055 | 0.51725 | 0.76635 | 0.92595 | 2.19845 | 2.29810 | 12.055 | 25.74 | 25.57 |
| VM | Frames with swaps | C | 0.58680 | 0.59180 | 0.60890 | 0.87560 | 1.03270 | 2.60580 | 3.70420 | 12.960 | 26.21 | 25.93 |
| AOT | Two callbacks | C | 0.20670 | 0.21070 | 0.21370 | 0.25920 | 0.29660 | 0.29660 | 0.37670 | 0.018 | 3.83 | 3.82 |
| AOT | Direct control | A0 | 0.46230 | 0.48340 | 0.59220 | 0.69490 | 0.75230 | 0.75230 | 1.64000 | 0.024 | 3.79 | 3.79 |
| AOT | Direct control | A | 0.45640 | 0.48950 | 0.51770 | 0.66410 | 0.67110 | 0.67110 | 0.80880 | 0.020 | 3.81 | 3.80 |
| AOT | Direct control | B | 0.22600 | 0.22690 | 0.25350 | 0.23450 | 0.24840 | 0.24840 | 0.28610 | 0.021 | 3.83 | 3.82 |
| AOT | Direct control | C | 0.22650 | 0.22730 | 0.22820 | 0.23610 | 0.25600 | 0.25600 | 0.31550 | 0.018 | 3.83 | 3.82 |
| AOT | Fresh pair | A0 | 4.62050 | 5.08270 | 6.20880 | 6.44300 | 7.13690 | 7.13690 | 7.30900 | 0.020 | 8.41 | 3.80 |
| AOT | Fresh pair | A | 4.26520 | 4.26590 | 4.29310 | 5.53030 | 7.22050 | 7.22050 | 7.95860 | 0.021 | 8.43 | 3.81 |
| AOT | Fresh pair | B | 1.80070 | 1.82470 | 1.83450 | 2.55080 | 2.65390 | 2.65390 | 6.30890 | 0.020 | 8.42 | 3.82 |
| AOT | Fresh pair | C | 2.36030 | 2.37560 | 2.39260 | 2.97450 | 3.90190 | 3.90190 | 5.63670 | 0.020 | 9.97 | 3.83 |
| AOT | Read helper | A0 | 4.99240 | 5.31880 | 5.82800 | 8.86190 | 8.90640 | 8.90640 | 9.07700 | 0.020 | 3.79 | 3.79 |
| AOT | Read helper | A | 4.81370 | 4.85940 | 4.87910 | 5.25050 | 7.27520 | 7.27520 | 7.37020 | 0.022 | 3.81 | 3.81 |
| AOT | Read helper | B | 4.06790 | 4.09330 | 4.14480 | 4.28520 | 4.50540 | 4.50540 | 6.34010 | 0.021 | 3.83 | 3.82 |
| AOT | Read helper | C | 3.87490 | 3.92360 | 3.93010 | 4.76020 | 5.15650 | 5.15650 | 5.59070 | 0.019 | 3.83 | 3.83 |
| AOT | Data record | A0 | 3.98990 | 4.63940 | 5.92420 | 6.86940 | 7.19700 | 7.19700 | 7.68780 | 0.030 | 6.86 | 3.79 |
| AOT | Data record | A | 3.75220 | 3.76880 | 3.82020 | 4.45270 | 5.89520 | 5.89520 | 7.13710 | 0.024 | 6.90 | 3.81 |
| AOT | Data record | B | 2.80770 | 2.81320 | 2.83350 | 3.28040 | 5.20080 | 5.20080 | 5.45080 | 0.020 | 6.91 | 3.83 |
| AOT | Data record | C | 2.51040 | 2.51510 | 2.51950 | 2.78910 | 3.13080 | 3.13080 | 6.85950 | 0.021 | 8.42 | 3.83 |
| AOT | Reused pair | A0 | 2.71470 | 3.31910 | 4.69780 | 4.90560 | 4.93500 | 4.93500 | 5.58070 | 0.020 | 3.80 | 3.79 |
| AOT | Reused pair | A | 2.53410 | 2.55310 | 2.58850 | 2.84590 | 4.08210 | 4.08210 | 4.13480 | 0.020 | 3.81 | 3.80 |
| AOT | Reused pair | B | 0.93080 | 0.93350 | 0.95600 | 1.11330 | 1.57810 | 1.57810 | 1.89910 | 0.020 | 3.84 | 3.84 |
| AOT | Reused pair | C | 1.13130 | 1.13570 | 1.14300 | 1.90960 | 2.08210 | 2.08210 | 2.12240 | 0.020 | 3.84 | 3.83 |
| AOT | Scalar loop | A0 | 2.57130 | 2.68870 | 4.12920 | 4.11860 | 4.24460 | 4.24460 | 4.99400 | 0.021 | 3.80 | 3.79 |
| AOT | Scalar loop | A | 2.38340 | 2.41170 | 2.44790 | 3.48090 | 3.53050 | 3.53050 | 3.55730 | 0.021 | 3.81 | 3.81 |
| AOT | Scalar loop | B | 0.42900 | 0.43650 | 0.45080 | 0.54020 | 0.56080 | 0.56080 | 0.61190 | 0.018 | 3.84 | 3.84 |
| AOT | Scalar loop | C | 0.43650 | 0.43650 | 0.43760 | 0.51970 | 0.60790 | 0.60790 | 0.77840 | 0.018 | 3.83 | 3.82 |
| AOT | Unused callback | C | 0.05280 | 0.05280 | 0.05280 | 0.05550 | 0.06460 | 0.06460 | 0.08420 | 0.017 | 3.82 | 3.82 |
| AOT | 512 actors | A0 | 0.91365 | 0.96853 | 1.13965 | 1.87400 | 1.99750 | 3.51805 | 4.57160 | 4.550 | 110.35 | 109.99 |
| AOT | 512 actors | A | 0.86720 | 0.88195 | 0.90460 | 1.45310 | 1.66690 | 3.29375 | 4.04350 | 4.210 | 110.16 | 109.90 |
| AOT | 512 actors | B | 0.82020 | 0.83787 | 0.84750 | 1.37410 | 1.60870 | 3.50565 | 3.83050 | 4.682 | 110.29 | 45.99 |
| AOT | 512 actors | C | 0.78550 | 0.79925 | 0.89070 | 1.29455 | 1.52780 | 1.88815 | 2.04970 | 4.298 | 22.02 | 21.87 |
| AOT | Combined, 120 actors | A0 | 0.24905 | 0.28650 | 0.39865 | 0.51900 | 0.58315 | 0.99075 | 1.42740 | 4.095 | 44.00 | 42.64 |
| AOT | Combined, 120 actors | A | 0.21920 | 0.22510 | 0.23095 | 0.35125 | 0.43365 | 0.73585 | 1.38380 | 3.672 | 43.94 | 42.64 |
| AOT | Combined, 120 actors | B | 0.21480 | 0.21760 | 0.22350 | 0.36775 | 0.43710 | 0.74010 | 0.77230 | 3.653 | 44.05 | 32.65 |
| AOT | Combined, 120 actors | C | 0.21690 | 0.22155 | 0.37670 | 0.35210 | 0.43265 | 0.62765 | 0.98970 | 3.586 | 21.90 | 21.89 |
| AOT | Frame, 120 actors | A0 | 0.24050 | 0.26703 | 0.41470 | 0.50385 | 0.55735 | 1.06190 | 1.40360 | 3.875 | 44.04 | 42.59 |
| AOT | Frame, 120 actors | A | 0.21500 | 0.21732 | 0.22210 | 0.37475 | 0.45170 | 0.90660 | 1.12840 | 3.524 | 43.91 | 42.62 |
| AOT | Frame, 120 actors | B | 0.21120 | 0.21345 | 0.21750 | 0.35305 | 0.42405 | 0.91580 | 1.19150 | 3.707 | 44.00 | 33.02 |
| AOT | Frame, 120 actors | C | 0.20595 | 0.20860 | 0.21470 | 0.33725 | 0.41660 | 0.62090 | 0.66140 | 3.604 | 21.90 | 21.89 |
| AOT | Ordinary gameplay | A0 | 0.22005 | 0.22698 | 0.27800 | 0.43350 | 0.48115 | 0.60305 | 0.68880 | 4.297 | 21.80 | 21.80 |
| AOT | Ordinary gameplay | A | 0.19645 | 0.19853 | 0.20400 | 0.30565 | 0.37955 | 0.55785 | 0.67540 | 3.686 | 21.77 | 21.77 |
| AOT | Ordinary gameplay | B | 0.19280 | 0.19555 | 0.29545 | 0.33770 | 0.40685 | 0.54945 | 0.63340 | 3.748 | 21.82 | 21.80 |
| AOT | Ordinary gameplay | C | 0.19130 | 0.19410 | 0.34360 | 0.29635 | 0.38980 | 0.57800 | 0.72870 | 3.867 | 21.81 | 21.80 |
| AOT | 512 reads | A0 | 0.82840 | 0.90840 | 1.13920 | 1.68470 | 1.80145 | 1.92400 | 2.54480 | 4.502 | 21.86 | 21.86 |
| AOT | 512 reads | A | 0.77680 | 0.78880 | 0.79680 | 1.24305 | 1.43075 | 1.60475 | 1.94030 | 4.185 | 21.91 | 21.91 |
| AOT | 512 reads | B | 0.74500 | 0.75623 | 0.76330 | 1.19785 | 1.42020 | 1.63865 | 1.93360 | 4.106 | 21.95 | 21.84 |
| AOT | 512 reads | C | 0.75740 | 0.76138 | 0.77240 | 1.24385 | 1.45880 | 1.75590 | 1.88790 | 4.075 | 21.92 | 21.82 |
| AOT | Reused buffer | A0 | 0.22545 | 0.23967 | 0.29925 | 0.45135 | 0.49730 | 0.60635 | 0.78560 | 3.920 | 21.80 | 21.80 |
| AOT | Reused buffer | A | 0.20320 | 0.20495 | 0.20990 | 0.35000 | 0.40850 | 0.57715 | 0.65550 | 3.680 | 21.77 | 21.77 |
| AOT | Reused buffer | B | 0.19570 | 0.19825 | 0.20170 | 0.30960 | 0.37890 | 0.49275 | 0.60190 | 3.917 | 21.84 | 21.84 |
| AOT | Reused buffer | C | 0.19530 | 0.19705 | 0.19910 | 0.28670 | 0.38945 | 0.51020 | 0.54100 | 3.829 | 21.87 | 21.84 |
| AOT | Scene cache | A0 | 0.22535 | 0.23273 | 0.39410 | 0.45530 | 0.50440 | 0.58690 | 1.06290 | 4.105 | 21.81 | 21.81 |
| AOT | Scene cache | A | 0.19750 | 0.20053 | 0.20370 | 0.30380 | 0.37555 | 0.50165 | 0.56950 | 3.491 | 21.77 | 21.77 |
| AOT | Scene cache | B | 0.19470 | 0.19655 | 0.19915 | 0.30510 | 0.37565 | 0.50505 | 0.57220 | 3.661 | 21.85 | 21.84 |
| AOT | Scene cache | C | 0.20210 | 0.27710 | 0.34855 | 0.38490 | 0.47455 | 0.66320 | 0.91610 | 3.663 | 21.87 | 21.87 |
| AOT | Frames with swaps | A0 | 0.22105 | 0.24207 | 0.38930 | 0.46090 | 0.50045 | 0.63530 | 2.24250 | 4.059 | 22.05 | 22.05 |
| AOT | Frames with swaps | A | 0.19980 | 0.20498 | 0.20565 | 0.32510 | 0.40530 | 0.54220 | 0.78260 | 3.678 | 22.02 | 22.02 |
| AOT | Frames with swaps | B | 0.19850 | 0.20050 | 0.21740 | 0.32010 | 0.39225 | 0.58055 | 0.64250 | 3.661 | 22.08 | 22.05 |
| AOT | Frames with swaps | C | 0.20380 | 0.20653 | 0.21130 | 0.33210 | 0.40155 | 0.57215 | 0.72610 | 3.581 | 22.10 | 22.09 |

## Allocations, collections and capacity

### VM allocations and pauses

Allocation columns use the median invocation of the separate diagnostic processes after warmup. Each VM-managed value can involve several allocator requests. GC totals cover 51 timed invocations per process without the allocation probe. Pause percentiles are medians of process summaries. The maximum is the worst observed pause across runs.

| Run | Work | GC objects | Requests | Requested B | Region peak B | Reserved B | GC count | GC ms | Pause median / p95 / p99 / max, ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A0 | Fresh pair | 100,000 | 200,000 | 23,200,000 | — | — | 1,245 | 226.423 | 0.15830 / 0.27410 / 0.39970 / 1.67640 |
| A0 | Data record | 100,000 | 200,000 | 8,800,000 | — | — | 1,245 | 173.225 | 0.11100 / 0.25610 / 0.35690 / 0.75810 |
| A0 | Read helper | 1 | 2 | 104 | — | — | 0 | 0.000 | — |
| A0 | Two callbacks | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 16.540 | 0.10535 / 0.19820 / 0.42860 / 0.48970 |
| A0 | Unused callback | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 18.465 | 0.15585 / 0.18440 / 0.27640 / 0.40530 |
| A0 | Reused pair | 1 | 2 | 232 | — | — | 0 | 0.000 | — |
| A0 | Direct control | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| A0 | Scalar loop | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| A | Fresh pair | 100,000 | 200,000 | 23,200,000 | — | — | 1,245 | 152.804 | 0.11730 / 0.18640 / 0.23570 / 0.57870 |
| A | Data record | 100,000 | 200,000 | 8,800,000 | — | — | 1,245 | 123.428 | 0.09020 / 0.14240 / 0.20250 / 0.43580 |
| A | Read helper | 1 | 2 | 104 | — | — | 0 | 0.000 | — |
| A | Two callbacks | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 11.067 | 0.08565 / 0.11010 / 0.15260 / 0.16740 |
| A | Unused callback | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 11.414 | 0.08440 / 0.11300 / 0.17940 / 0.28040 |
| A | Reused pair | 1 | 2 | 232 | — | — | 0 | 0.000 | — |
| A | Direct control | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| A | Scalar loop | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| B | Fresh pair | 100,000 | 200,000 | 23,200,000 | — | — | 1,245 | 142.089 | 0.10920 / 0.18190 / 0.23080 / 0.69730 |
| B | Data record | 100,000 | 200,000 | 8,800,000 | — | — | 1,245 | 120.590 | 0.08950 / 0.15660 / 0.19530 / 0.42570 |
| B | Read helper | 1 | 2 | 104 | — | — | 0 | 0.000 | — |
| B | Two callbacks | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 10.825 | 0.08475 / 0.10540 / 0.13200 / 0.16910 |
| B | Unused callback | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 11.313 | 0.08455 / 0.13130 / 0.15880 / 0.40900 |
| B | Reused pair | 1 | 2 | 232 | — | — | 0 | 0.000 | — |
| B | Direct control | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| B | Scalar loop | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| C | Fresh pair | 0 | 0 | 0 | 6,400,000 | 7,336,272 | 0 | 0.000 | — |
| C | Data record | 0 | 0 | 0 | 6,400,000 | 7,336,272 | 0 | 0.000 | — |
| C | Read helper | 1 | 2 | 104 | — | — | 0 | 0.000 | — |
| C | Two callbacks | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 11.381 | 0.08610 / 0.11950 / 0.20730 / 0.28300 |
| C | Unused callback | 10,002 | 20,002 | 1,120,160 | — | — | 124 | 10.820 | 0.08410 / 0.10000 / 0.16310 / 0.19340 |
| C | Reused pair | 1 | 2 | 232 | — | — | 0 | 0.000 | — |
| C | Direct control | 0 | 0 | 0 | — | — | 0 | 0.000 | — |
| C | Scalar loop | 0 | 0 | 0 | — | — | 0 | 0.000 | — |

### Native microbenchmarks

Native execution has no garbage collector. Allocation counts refer to calls to the external allocator. The steady runs rewind the host arena before each invocation. Reused regional pages remain reserved, so zero new requests can coexist with a nonzero regional peak. The continuous capacity probe below never rewinds the arena.

| Run | Work | Host calls | Requested B | Host cursor B | Region peak B | Reserved B | Reset ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| A0 | Direct control | 0 | 0 | 0 | — | — | — |
| A0 | Fresh pair | 100,000 | 4,800,000 | 4,800,000 | — | — | — |
| A0 | Read helper | 1 | 48 | 48 | — | — | — |
| A0 | Data record | 100,000 | 3,200,000 | 3,200,000 | — | — | — |
| A0 | Reused pair | 1 | 48 | 48 | — | — | — |
| A0 | Scalar loop | 0 | 0 | 0 | — | — | — |
| A | Direct control | 0 | 0 | 0 | — | — | — |
| A | Fresh pair | 100,000 | 4,800,000 | 4,800,000 | — | — | — |
| A | Read helper | 1 | 48 | 48 | — | — | — |
| A | Data record | 100,000 | 3,200,000 | 3,200,000 | — | — | — |
| A | Reused pair | 1 | 48 | 48 | — | — | — |
| A | Scalar loop | 0 | 0 | 0 | — | — | — |
| B | Direct control | 0 | 0 | 0 | — | — | — |
| B | Fresh pair | 100,000 | 4,800,000 | 4,800,000 | — | — | — |
| B | Read helper | 1 | 48 | 48 | — | — | — |
| B | Data record | 100,000 | 3,200,000 | 3,200,000 | — | — | — |
| B | Reused pair | 1 | 48 | 48 | — | — | — |
| B | Scalar loop | 0 | 0 | 0 | — | — | — |
| C | Two callbacks | 0 | 0 | 0 | — | — | — |
| C | Direct control | 0 | 0 | 0 | — | — | — |
| C | Fresh pair | 0 | 0 | 0 | 6,400,000 | 7,336,272 | 0.000300 |
| C | Read helper | 1 | 48 | 48 | — | — | — |
| C | Data record | 0 | 0 | 0 | 4,800,000 | 5,239,072 | 0.000100 |
| C | Reused pair | 1 | 48 | 48 | — | — | — |
| C | Scalar loop | 0 | 0 | 0 | — | — | — |
| C | Unused callback | 0 | 0 | 0 | — | — | — |

### Gameplay by runtime

VM collections and pause times cover 1,000 timed updates. The script host exposes no per-update VM allocation counter. Native retained bytes and tracked ordinary allocation count include startup, warmup and all updates before teardown. Native retained bytes include regional reservation while the distinct regional request count appears in the next table.

| Run | Work | VM GC count | VM GC ms | VM pause median / p95 / p99 / max, ms | AOT allocations | AOT bytes |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| A0 | 512 actors | 251 | 99.8492 | 0.36605 / 0.60690 / 0.68130 / 1.58720 | 1,146,881 | 45,875,232 |
| A0 | Combined, 120 actors | 118 | 41.4484 | 0.33770 / 0.54520 / 0.61415 / 0.95490 | 268,802 | 10,752,128 |
| A0 | Frame, 120 actors | 60 | 28.9077 | 0.44388 / 0.64220 / 0.68745 / 0.94360 | 268,801 | 10,752,032 |
| A0 | Ordinary gameplay | 1 | 2.1058 | 2.10575 / 2.10575 / 2.10575 / 3.01810 | 1 | 32 |
| A0 | 512 reads | 1 | 2.5374 | 2.53740 / 2.53740 / 2.53740 / 3.02530 | 1 | 32 |
| A0 | Reused buffer | 1 | 2.1353 | 2.13535 / 2.13535 / 2.13535 / 2.52390 | 2 | 96 |
| A0 | Scene cache | 1 | 2.0022 | 2.00220 / 2.00220 / 2.00220 / 2.78820 | 2 | 128 |
| A0 | Frames with swaps | 1 | 2.1080 | 2.10800 / 2.10800 / 2.10800 / 2.70780 | 102 | 8,128 |
| A | 512 actors | 251 | 43.7932 | 0.14465 / 0.31325 / 0.41310 / 0.84780 | 1,146,881 | 45,875,232 |
| A | Combined, 120 actors | 118 | 18.1568 | 0.14222 / 0.23300 / 0.28680 / 0.64150 | 268,802 | 10,752,128 |
| A | Frame, 120 actors | 60 | 11.1875 | 0.16065 / 0.31575 / 0.35675 / 0.66440 | 268,801 | 10,752,032 |
| A | Ordinary gameplay | 1 | 1.9467 | 1.94670 / 1.94670 / 1.94670 / 2.35300 | 1 | 32 |
| A | 512 reads | 1 | 1.8276 | 1.82760 / 1.82760 / 1.82760 / 2.57000 | 1 | 32 |
| A | Reused buffer | 1 | 1.7291 | 1.72910 / 1.72910 / 1.72910 / 2.64290 | 2 | 96 |
| A | Scene cache | 1 | 1.7103 | 1.71030 / 1.71030 / 1.71030 / 1.85040 | 2 | 128 |
| A | Frames with swaps | 1 | 1.7947 | 1.79465 / 1.79465 / 1.79465 / 2.65600 | 102 | 8,128 |
| B | 512 actors | 251 | 43.9828 | 0.14960 / 0.29265 / 0.40585 / 0.70700 | 1,146,881 | 45,875,232 |
| B | Combined, 120 actors | 118 | 17.5286 | 0.13548 / 0.22880 / 0.26955 / 0.42770 | 268,802 | 10,752,128 |
| B | Frame, 120 actors | 60 | 10.3643 | 0.14943 / 0.28695 / 0.36660 / 0.42990 | 268,801 | 10,752,032 |
| B | Ordinary gameplay | 1 | 2.0222 | 2.02220 / 2.02220 / 2.02220 / 2.90710 | 1 | 32 |
| B | 512 reads | 1 | 1.9704 | 1.97035 / 1.97035 / 1.97035 / 2.16570 | 1 | 32 |
| B | Reused buffer | 1 | 1.7535 | 1.75355 / 1.75355 / 1.75355 / 2.00230 | 2 | 96 |
| B | Scene cache | 1 | 1.9369 | 1.93690 / 1.93690 / 1.93690 / 2.05310 | 2 | 128 |
| B | Frames with swaps | 1 | 1.6454 | 1.64540 / 1.64540 / 1.64540 / 1.76110 | 102 | 8,128 |
| C | 512 actors | 1 | 2.0398 | 2.03985 / 2.03985 / 2.03985 / 2.17780 | 1 | 61,568 |
| C | Combined, 120 actors | 60 | 8.2623 | 0.12243 / 0.21945 / 0.27665 / 0.30060 | 1 | 32,896 |
| C | Frame, 120 actors | 1 | 1.9504 | 1.95040 / 1.95040 / 1.95040 / 2.17910 | 1 | 28,776 |
| C | Ordinary gameplay | 1 | 1.9204 | 1.92040 / 1.92040 / 1.92040 / 2.91590 | 1 | 32 |
| C | 512 reads | 1 | 2.1013 | 2.10130 / 2.10130 / 2.10130 / 2.54040 | 1 | 32 |
| C | Reused buffer | 1 | 1.7633 | 1.76335 / 1.76335 / 1.76335 / 2.59320 | 2 | 96 |
| C | Scene cache | 1 | 1.9050 | 1.90500 / 1.90500 / 1.90500 / 2.69270 | 1 | 4,152 |
| C | Frames with swaps | 1 | 1.9642 | 1.96420 / 1.96420 / 1.96420 / 2.75090 | 1 | 4,152 |

## Scene changes, reset and process memory

### Live and retained regional storage in C

Active values are measured after the final frame and before removing the plugin. Frame storage is zero at that point. A live scene slot can still own data. Requests and bytes are cumulative arena work. A reset describes the time inside region retirement, including scene resets when applicable, divided by the completed frame count. Time is in microseconds per frame. Counts include the 120 warmups except in the uninterrupted workload.

| Runtime | Work | Frames | Scene resets | Requests | Total B | Peak live B | Reserved B | Live B | Roots | μs per frame |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VM | 512 actors | 1,120 | 0 | 1,146,880 | 77,987,840 | 69,632 | 127,096 | 0 | 0 | 0.094 |
| VM | Combined, 120 actors | 1,120 | 0 | 268,802 | 18,278,528 | 16,448 | 32,864 | 128 | 1 | 0.060 |
| VM | Frame, 120 actors | 1,120 | 0 | 268,800 | 18,278,400 | 16,320 | 28,744 | 0 | 0 | 0.057 |
| VM | Scene cache | 1,120 | 0 | 2 | 128 | 128 | 4,120 | 128 | 1 | 0.044 |
| VM | Frames with swaps | 1,120 | 100 | 202 | 12,928 | 128 | 4,120 | 128 | 1 | 0.051 |
| VM | Uninterrupted | 10,000 | 100 | 2,400,202 | 163,212,928 | 16,448 | 32,864 | 128 | 1 | 0.059 |
| AOT | 512 actors | 1,120 | 0 | 1,146,880 | 64,225,280 | 57,344 | 61,536 | 0 | 0 | 0.065 |
| AOT | Combined, 120 actors | 1,120 | 0 | 268,802 | 15,052,928 | 13,568 | 32,864 | 128 | 1 | 0.058 |
| AOT | Frame, 120 actors | 1,120 | 0 | 268,800 | 15,052,800 | 13,440 | 28,744 | 0 | 0 | 0.059 |
| AOT | Scene cache | 1,120 | 0 | 2 | 128 | 128 | 4,120 | 128 | 1 | 0.043 |
| AOT | Frames with swaps | 1,120 | 100 | 202 | 12,928 | 128 | 4,120 | 128 | 1 | 0.049 |
| AOT | Uninterrupted | 10,000 | 100 | 2,400,202 | 134,412,928 | 13,568 | 32,864 | 128 | 1 | 0.053 |

### Committed scene installations

Each swaps process commits 100 replacements after warmup. The runner also checks a failed request and a superseded request. The steady frame and installation timers do not overlap. Values below are milliseconds per installation.

| Runtime | Run | Median | Min | Max | p95 | A0 → A | A → B | B → C | A → C |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VM | A0 | 0.031650 | 0.023850 | 0.039600 | 0.051250 | — | — | — | — |
| VM | A | 0.012675 | 0.012550 | 0.013550 | 0.020750 | -0.018975 / +60.0% ? | — | — | — |
| VM | B | 0.013525 | 0.013150 | 0.014700 | 0.023450 | — | +0.000850 / -6.7% ? | — | — |
| VM | C | 0.014450 | 0.013550 | 0.014850 | 0.022500 | — | — | +0.000925 / -6.8% ? | +0.001775 / -14.0% ? |
| AOT | A0 | 0.016675 | 0.010500 | 0.023850 | 0.028550 | — | — | — | — |
| AOT | A | 0.007600 | 0.007250 | 0.008500 | 0.012800 | -0.009075 / +54.4% ? | — | — | — |
| AOT | B | 0.007900 | 0.007550 | 0.008350 | 0.012900 | — | +0.000300 / -3.9% ? | — | — |
| AOT | C | 0.008375 | 0.008250 | 0.009200 | 0.013900 | — | — | +0.000475 / -6.0% ? | +0.000775 / -10.2% ? |

### Uninterrupted capacity and process memory

The first limit is the one-based index of the failed call. Last is the cumulative game checksum or the last completed invocation's result. The host column is the native allocator cursor or retained host allocation total in bytes. Working set includes engine code, libraries and host data. A process working set measured after teardown can still contain committed allocator pages. It measures a different quantity from the retained storage of a retired region.

| Runtime | Work | Run | Completed | First limit | Last | Host B | Region peak B | Reserved B | Peak MiB | After MiB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| VM | Fresh pair calls | A0 | 20 | — | 5,000,050,000 | — | — | — | 5.73 | 4.65 |
| VM | Fresh pair calls | A | 20 | — | 5,000,050,000 | — | — | — | 5.74 | 4.63 |
| VM | Fresh pair calls | B | 20 | — | 5,000,050,000 | — | — | — | 5.77 | 4.66 |
| VM | Fresh pair calls | C | 20 | — | 5,000,050,000 | — | 6,400,000 | 7,336,272 | 10.82 | 4.44 |
| VM | Combined updates | A0 | 10,000 | — | 275,376,240 | — | — | — | 26.88 | 25.06 |
| VM | Combined updates | A | 10,000 | — | 275,376,240 | — | — | — | 24.76 | 24.56 |
| VM | Combined updates | B | 10,000 | — | 275,376,240 | — | — | — | 25.05 | 25.05 |
| VM | Combined updates | C | 10,000 | — | 275,376,240 | — | 16,448 | 32,864 | 25.41 | 25.37 |
| AOT | Fresh pair calls | A0 | 13 | 14 | 5,000,050,000 | 62,400,000 | — | — | 67.79 | 3.79 |
| AOT | Fresh pair calls | A | 13 | 14 | 5,000,050,000 | 62,400,000 | — | — | 67.81 | 3.80 |
| AOT | Fresh pair calls | B | 13 | 14 | 5,000,050,000 | 62,400,000 | — | — | 67.83 | 3.82 |
| AOT | Fresh pair calls | C | 20 | — | 5,000,050,000 | 7,336,272 | 6,400,000 | 7,336,272 | 9.95 | 3.83 |
| AOT | Combined updates | A0 | 6,989 | 6,990 | 192,356,520 | 67,108,848 | — | — | 150.73 | 150.73 |
| AOT | Combined updates | A | 6,989 | 6,990 | 192,356,520 | 67,108,848 | — | — | 150.67 | 150.67 |
| AOT | Combined updates | B | 6,989 | 6,990 | 192,356,520 | 67,108,848 | — | — | 150.64 | 22.59 |
| AOT | Combined updates | C | 10,000 | — | 275,376,240 | 32,896 | 13,568 | 32,864 | 22.06 | 22.06 |

## Reproduction and limits

### First run and follow-up

The first native opt-in build regressed on both 100,000-iteration cases. Records rose from 6.6805 to 10.5213 ms (+57.5%) and fresh pairs from 6.2867 to 8.5760 ms (+36.4%). Both exceeded the prespecified threshold. VM records fell from 55.5722 to 25.1531 ms (54.7% saved). VM pairs improved relative to B, with an inconclusive A to C change. Gameplay timings did not establish a general speedup.

The follow-up specializes known regional field offsets, avoids redundant ordinary copies during checked packing, and simplifies the native scalar and integer path. A loan can still refer to a managed instance and retains named lookup. Region identifiers, type and bounds checks, and frame retirement are included in the measurements. The follow-up also includes the task and diagnostic fixes. Each run compares its own replayed control because machine load can change between runs.

### Local raw data

Folders are relative to the project root. Each ZIP contains the copied harness, per-process CSV files and logs, manifests, summaries and command records. The working folders also retain binaries, linked dependencies and source snapshots. The local artifacts are outside version control.

- Original A0 closed 2026-12-31T13:30:19.707647+00:00 with 167 processes, 1056 production files and 581 hashed files. `.build-tools/lifetime097-A0/manifest.json` has SHA-256 `a2b5d9084af0104ab0fb7b4b5fe0901ebeb2a2054941c37cb9c01ffac2cd77a7`.

- First ABC closed 2026-12-31T17:19:52.177758+00:00 with 504 processes, 1068 production files and 1325 hashed files. `.build-tools/lifetime097-ABC/manifest.json` has SHA-256 `b7f85157177194500f04474e9760e10e037d9421364c0407bd671d3079c711b0`.

- Final ABC closed 2027-01-01T02:20:29.636773+00:00 with 504 processes, 1069 production files and 1325 hashed files. `.build-tools/lifetime097-ABC-3/manifest.json` has SHA-256 `10ac50dbcace811410111740db6131e2754a320bb085aa1ee017b9216ac15d0a`.

- `.build-tools/lifetime097-ABC-samples.zip` has SHA-256 `b3d3bf96d74090dfd684aa428ba6862ceb8210277934eff1fa288bbd05f3647e`.

- `.build-tools/lifetime097-ABC-3-samples.zip` has SHA-256 `76daaeb25b010ea2abad0883e0b04be4ed3441bbd1f855fcf6ee45f921692cee`.

Each final sample was checked against the frozen oracle and the per-process summaries were recomputed. The six rotations cover 48 gameplay traces. Visit counts, results, fixed steps, change ticks and installs agree across variants and runtimes for every trace. The native stress limit is a capacity outcome. Timings over different amounts of completed work are excluded.

This measures one actual update scheduler run with the engine plugin, ECS queries, component changes, script execution and cleanup. An inner per-actor loop models 0, 1, 2 or 8 fixed steps. Separate lifecycle tests cover the actual physics schedules. The benchmark excludes the physics solver, drawing, presentation and GPU work. A frame delta in this test does not predict the FPS of a rendered game.

Native ordinary usage is allocator high water. It differs from active regional bytes, reservation and total process memory. VM diagnostic requests include internal allocation activity and counted GC objects. ECS gameplay has no isolated per-frame count of ordinary VM allocations. Collection totals cover the timed interval. Blank counters are unavailable on that host or in that mode, including GC on native AOT. The JSON file retains per-process observations, commit counters and pairwise metric differences.

See [verification](verification.md) for semantic checks, the environments exercised and outstanding platform coverage.
