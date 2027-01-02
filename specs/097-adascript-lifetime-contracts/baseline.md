# Original AdaScript measurements on Windows

[Protocol](spec.md#benchmark-first-then-change-gravity) · [Runner](../../Benchmarks/AdaScriptLifetime/README.md)

A0 finished on **2026-12-31 at 13:30:19 UTC**, before any production change for this feature. This is the original run. The later A replay uses these same binaries. The numbers below establish costs and limits on this machine.

## Reproduction record

- The engine build ran from 2026-12-31T13:14:24.888885+00:00 to 2026-12-31T13:27:07.142489+00:00. Measurement preparation started at 2026-12-31T13:27:35.609788+00:00. The archive closed at 2026-12-31T13:30:19.707647+00:00.
- The original checkout was `29a83cfb95660fbefee68a4143fb4b58c6dabcf3` with local edits. `input/` contains the actual 1056 production inputs. A separate working copy matched the frozen hashes before and after timing. `inputs.json` also identifies the 11 harness inputs. The old compiler received only unannotated variants.
- The archive is `.build-tools/lifetime097-A0` in the AdaEngine working directory. Retain the full directory, including `link-inputs.zip`, runtime DLLs, raw runs, executables, commands, environment and source inventories. `manifest.json` seals 581 files, including the inventory. Its independent SHA-256 digest is `a2b5d9084af0104ab0fb7b4b5fe0901ebeb2a2054941c37cb9c01ffac2cd77a7`.
- Windows 11 build 26300, AMD64 Family 25 Model 97 Stepping 2, AuthenticAMD, high performance power plan, Swift 6.3.1, Clang 21.1.6, Python 3.12.14. Release Swift and Clang `-O2`, bundled Gravity, 4,096 allocation GC setting, native limit 67,108,864 bytes, deterministic ascending IDs and tick trace 0, 1, 2, 8. Exact flags and dependency hashes are in the archive.
- All 167 child processes exited normally. One deliberate wrong expectation at 2026-12-31T13:27:59.999927+00:00 rejected an actual sum of 5,000,050,000 against 5,000,050,001. It appears only in `negative.json` and the separate negative raw files. Verified the sealed original with `run.verify_old`, counts per case and successful exits.
- Each micro series has 3 × (5 warmups + 51 measured calls). Gameplay has 6 × (120 warmups + 1,000 measured updates), including 100 replacements per swaps process. Capacity and stress each use one uninterrupted process per backend. The old native combined case directly doubles the calculation. There is no old AOT closure measurement.

| Evidence | SHA-256 |
| --- | --- |
| `inputs.json` | `d3cc22326d87e9ab9d3131a1d855a9116044387b850f83ea5ba31f75a770be39` |
| `environment.json` | `6953ccc83ab21bcbf1c476e59f8e02245bba0e192b7a81aa2a7e9ea122ec5a36` |
| `engine.json` | `9ae15bb5d077718b27b2f8b9baab71be97dbd5872eb504fbc9c10188d23ed274` |
| `dependencies.json` | `f2dbc83c4d5e82d73da92ca649f6f3ac5e6b619787a39696128a316b815f85fa` |
| `runtime.json` | `9b97fb86b13b42ccb1e495c24737978506702c2d14d25406e0e98f99c21179d1` |
| `harness/run.py` | `c5b0583b05e68b2045023f7ae57ae9e8a0214a7993dfc9aa8195833f03e5f674` |
| `A0/game.exe` | `5675c5071885eff493f8ab1dbb0daad87d7b2bd0a26a547e6e62a36ed5639d02` |
| `A0/vm/host.exe` | `e91470c8c17566f2c95e798da0638856956ee3bce8b567500c905301ea0d664f` |
| `A0/aot/host.exe` | `ff9ab707ddfbccc3ff6fffce8c034bf742bde7de0348e08ec6116bd1e535a281` |
| `summary.json` | `c7725922705d0bcc91a333afa945b61feb343a44ba8779140fdfd2f7b6b83ef9` |
| `executions.jsonl` | `1cd8f2efab9b3d7879fdeb3cfc37dae8d91a697351d58322212be66006f34197` |
| `negative.json` | `422f78167d66ddf666a175fa26383c9954afcdfe6b1789073b8a8910371eb6f2` |
| `link-inputs.zip` | `bf16d11547d8c7aa9bc0e90cc818d89ea97380a82c14ccb94e139a54803ad271` |

## Observations

The VM diagnostic pass counts 100,000 managed pairs and 23,200,000 requested allocator bytes per fresh-pair invocation. AOT requests 4,800,000 bytes for the same sum. These counts describe different allocators. With no ordinary arena rewind, native processing completes 13 full invocations and runs out of storage on number 14. In combined gameplay it completes 6,989 updates and stops on update 6,990. VM completes all 10,000 updates with a final total of 275,376,240.

The workload measures a deterministic script and scheduler on this host. It simulates damage increments for fixed ticks inside each system. Nested scheduler lifetimes require separate tests. Old backends have no region counters. VM request counts are available for the instrumented microbenchmarks only. Full process working set includes Swift and the engine. A limit is a capacity observation. Do not compare unequal run lengths for speed.

Generated 2026-12-31T13:30:18.985961+00:00. Durations are in milliseconds. Each row summarizes per-process medians. Frame timings exclude setup and verification. Installation is measured separately.

| Run | Backend | Work | Processes | Samples | Median | Min | Max | p95 | p99 | Worst | GC count | GC ms | Peak working MiB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| A0 | vm | capacity | 1 | 20 | 20.519450 | 20.519450 | 20.519450 | 26.007300 | 26.350400 | 26.350400 | 488 | 75.55610 | 5.7 |
| A0 | vm | game-chunks | 6 | 1000 | 2.746625 | 2.620200 | 3.127850 | 4.527150 | 5.018550 | 7.519700 | 251 | 99.84915 | 25.0 |
| A0 | vm | game-combined | 6 | 1000 | 0.704825 | 0.668900 | 0.946000 | 1.201950 | 1.471050 | 1.962500 | 118 | 41.44835 | 24.8 |
| A0 | vm | game-frame | 6 | 1000 | 0.741275 | 0.628150 | 0.942800 | 1.200350 | 1.661450 | 2.344400 | 60 | 28.90765 | 25.0 |
| A0 | vm | game-legacy | 6 | 1000 | 0.555125 | 0.533000 | 0.590500 | 0.989000 | 1.070100 | 4.045000 | 1 | 2.10575 | 27.6 |
| A0 | vm | game-read | 6 | 1000 | 2.336175 | 2.224700 | 2.721650 | 3.977600 | 4.163300 | 7.102600 | 1 | 2.53740 | 25.5 |
| A0 | vm | game-reuse | 6 | 1000 | 0.605400 | 0.568950 | 0.624550 | 1.048500 | 1.121150 | 3.706900 | 1 | 2.13535 | 25.5 |
| A0 | vm | game-scene | 6 | 1000 | 0.565650 | 0.552550 | 0.640800 | 0.981100 | 1.088350 | 3.681700 | 1 | 2.00220 | 25.5 |
| A0 | vm | game-swaps | 6 | 1000 | 0.561225 | 0.544750 | 0.600900 | 0.943000 | 1.048700 | 3.676700 | 1 | 2.10800 | 25.8 |
| A0 | vm | micro-captured | 3 | 51 | 2.073500 | 1.807400 | 2.105600 | 3.050400 | 3.268100 | 3.722300 | 124 | 16.53960 | 5.2 |
| A0 | vm | micro-direct | 3 | 51 | 0.974200 | 0.744700 | 1.021500 | 1.050300 | 1.097100 | 1.372600 | 0 | 0.00000 | 4.6 |
| A0 | vm | micro-fresh | 3 | 51 | 24.216300 | 21.375800 | 29.322600 | 30.180300 | 30.754900 | 35.980000 | 1245 | 226.42340 | 5.9 |
| A0 | vm | micro-helper | 3 | 51 | 21.253000 | 19.949700 | 23.002000 | 24.984900 | 25.734800 | 26.136400 | 0 | 0.00000 | 4.6 |
| A0 | vm | micro-objects | 3 | 51 | 42.645000 | 41.307100 | 50.047300 | 56.702500 | 60.203900 | 64.484100 | 1245 | 173.22500 | 5.2 |
| A0 | vm | micro-reuse | 3 | 51 | 9.902900 | 9.600500 | 9.916300 | 12.819200 | 13.589100 | 13.681900 | 0 | 0.00000 | 4.6 |
| A0 | vm | micro-scalar | 3 | 51 | 1.775700 | 1.719100 | 2.321900 | 2.455000 | 2.561700 | 3.973500 | 0 | 0.00000 | 4.6 |
| A0 | vm | micro-skipped | 3 | 51 | 1.685000 | 1.553800 | 1.870700 | 2.255300 | 2.571700 | 2.621000 | 124 | 18.46520 | 5.2 |
| A0 | vm | stress | 1 | 10000 | 0.697850 | 0.697850 | 0.697850 | 1.261000 | 1.651800 | 2.712300 | 1184 | 363.08510 | 26.9 |
| A0 | aot | capacity | 1 | 13 | 5.682500 | 5.682500 | 5.682500 | 7.777900 | 7.777900 | 7.777900 | n/a | n/a | 67.8 |
| A0 | aot | game-chunks | 6 | 1000 | 0.968525 | 0.913650 | 1.139650 | 1.874000 | 1.997500 | 4.571600 | n/a | n/a | 110.6 |
| A0 | aot | game-combined | 6 | 1000 | 0.286500 | 0.249050 | 0.398650 | 0.519000 | 0.583150 | 1.427400 | n/a | n/a | 44.1 |
| A0 | aot | game-frame | 6 | 1000 | 0.267025 | 0.240500 | 0.414700 | 0.503850 | 0.557350 | 1.403600 | n/a | n/a | 44.2 |
| A0 | aot | game-legacy | 6 | 1000 | 0.226975 | 0.220050 | 0.278000 | 0.433500 | 0.481150 | 0.688800 | n/a | n/a | 21.8 |
| A0 | aot | game-read | 6 | 1000 | 0.908400 | 0.828400 | 1.139200 | 1.684700 | 1.801450 | 2.544800 | n/a | n/a | 22.0 |
| A0 | aot | game-reuse | 6 | 1000 | 0.239675 | 0.225450 | 0.299250 | 0.451350 | 0.497300 | 0.785600 | n/a | n/a | 21.8 |
| A0 | aot | game-scene | 6 | 1000 | 0.232725 | 0.225350 | 0.394100 | 0.455300 | 0.504400 | 1.062900 | n/a | n/a | 21.8 |
| A0 | aot | game-swaps | 6 | 1000 | 0.242075 | 0.221050 | 0.389300 | 0.460900 | 0.500450 | 2.242500 | n/a | n/a | 22.1 |
| A0 | aot | micro-direct | 3 | 51 | 0.483400 | 0.462300 | 0.592200 | 0.694900 | 0.752300 | 1.640000 | n/a | n/a | 3.8 |
| A0 | aot | micro-fresh | 3 | 51 | 5.082700 | 4.620500 | 6.208800 | 6.443000 | 7.136900 | 7.309000 | n/a | n/a | 8.4 |
| A0 | aot | micro-helper | 3 | 51 | 5.318800 | 4.992400 | 5.828000 | 8.861900 | 8.906400 | 9.077000 | n/a | n/a | 3.8 |
| A0 | aot | micro-objects | 3 | 51 | 4.639400 | 3.989900 | 5.924200 | 6.869400 | 7.197000 | 7.687800 | n/a | n/a | 6.9 |
| A0 | aot | micro-reuse | 3 | 51 | 3.319100 | 2.714700 | 4.697800 | 4.905600 | 4.935000 | 5.580700 | n/a | n/a | 3.8 |
| A0 | aot | micro-scalar | 3 | 51 | 2.688700 | 2.571300 | 4.129200 | 4.118600 | 4.244600 | 4.994000 | n/a | n/a | 4.3 |
| A0 | aot | stress | 1 | 6989 | 0.263200 | 0.263200 | 0.263200 | 0.508000 | 0.571100 | 4.293300 | n/a | n/a | 150.7 |

GC totals are per run. Native execution has no GC. Process memory includes Swift, libraries and host setup. See summary.json for phase-specific process memory, startup, native usage, pause distribution and reset measurements. VM allocation requests are from diagnostic builds only. They include C buffer requests and differ from managed objects. Raw files include warmups at nonpositive indices. Limits and interrupted runs are capacity results.

- A0 vm capacity completed all 20 samples.
- A0 vm stress completed all 10000 samples.
- A0 aot capacity completed 13 samples. First limit at 14.
- A0 aot stress completed 6989 samples. First limit at 6990.
