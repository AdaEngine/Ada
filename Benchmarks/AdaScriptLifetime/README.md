# AdaScript lifetime benchmarks

Measure each host against its own previous version. The [approved protocol](../../specs/097-adascript-lifetime-contracts/spec.md#benchmark-first-then-change-gravity) defines which work is comparable. Use the [baseline](../../specs/097-adascript-lifetime-contracts/baseline.md) and [comparison](../../specs/097-adascript-lifetime-contracts/comparison.md) for the recorded campaigns.

## Run on Windows x86-64

Use the repository's pinned Swift toolchain on a Windows machine with the MSVC SDK, Clang and Python 3.11 or later. Run `python ada_tool.py doctor`. Prepare the Studio release build and the AdaScriptTest target through the root tool before starting. The builder reads their SwiftPM description and dependency objects under `.build-tools/ada-tool/windows-x86_64/build/studio/x86_64-unknown-windows-msvc/release`. It compiles the bundled Gravity sources and the selected Swift modules into each archive. Keep the underlying dependency build unchanged throughout. Do not select an external Gravity package.

Use fresh names for both archives. After the unit tests, run the first two benchmark commands on the original production tree. Verify the sealed original before editing production. Run the final two commands on the changed production tree. For a separate source checkout, add `--engine-root <absolute-path>` to both commands in that pair.

~~~powershell
python -m unittest discover Benchmarks/AdaScriptLifetime
python Benchmarks/AdaScriptLifetime/run.py compile --out .build-tools/old
python Benchmarks/AdaScriptLifetime/run.py baseline --prepared --out .build-tools/old

python Benchmarks/AdaScriptLifetime/run.py compile --out .build-tools/new
python Benchmarks/AdaScriptLifetime/run.py compare --prepared --out .build-tools/new --baseline .build-tools/old
~~~

Keep both directories. An input or harness hash mismatch invalidates a comparison. Never edit a sealed archive. A change to a workload or oracle requires a new original-version measurement before changing the implementation. Let the serial measurement run without competing builds. The negative check intentionally changes one expected sum by one and records the rejection separately in `negative.json`.

## Read the evidence

- `inputs.json` identifies each source in `input` and `harness`. `environment.json` records compiler versions, CPU and power mode. `engine.json` identifies the uninstrumented and diagnostic builds. `commands.jsonl` records their commands.
- `A0` contains legacy programs and executables. A replays those binaries. B uses the new build and byte-identical legacy programs. C activates the marked lines in the three fixtures. The runner compares legacy inputs, dependencies and runtime DLLs before measuring.
- `executions.jsonl` identifies each fresh process. `raw/<variant>/<backend>` holds the CSV and matching log. Indices at or below zero are warmups. Each microbenchmark has three processes of five warmups and 51 measurements. Each gameplay case has six processes of 120 warmups and 1,000 measurements. Comparison blocks use all permutations of A, B and C for gameplay.
- `summary.json` gives the observations per process. `comparison.json` contains paired deltas, ranges and repeatability decisions for comparable series. `report.md` summarizes time in milliseconds. `manifest.json` seals the evidence. Hash that file independently and keep the digest with the dated report.

## What is timed

The scalar, fresh pair and reused pair cases each sum 100,000 terms. The read helper and data-object cases do the same work with class fields. The callback cases check both 20,000 calls and zero calls over 10,000 iterations. Old native execution has a direct-call reference only. A native closure on C has no earlier native closure timing. The native combined workload also changes the callback form and cannot establish a closure speedup.

Gameplay uses real scheduling, components, two archetypes and either 120 or 512 actors. Each system simulates the same repeating 0, 1, 2 and 8 damage increments. This trace isolates the scripted work. Actual nested physics schedulers have separate lifecycle tests. The host checks every actor, visit and change tick outside the scheduler interval. The scene case replaces a four-element cache explicitly on legacy input. C uses a scene slot. The swaps case measures 100 installations per process and separately exercises rejected and superseded requests. The stress case keeps one module across 10,000 frames and 100 replacements or stops at its first capacity failure.

Micro timings cover one invocation including scheduled retirement. The native micro host rewinds its 64 MiB ordinary arena between independent invocations outside timing. The separate continuous capacity series never rewinds. Gameplay preserves the native module's ordinary storage throughout each run. Startup, verification and file output are outside the timed interval. Replacement time is separate from the update.

The VM collector supplies pause samples. A separate diagnostic VM build counts successful allocation requests and managed objects with forced collections outside the timed measurements. Native ordinary allocation counts come from the host allocator. Scoped high-water bytes and retained capacity are separate from ordinary allocations. Process working set and commit include Swift and the host. Missing observations are unavailable. A native GC measurement is inapplicable. A difference must exceed the larger of original spread and replay drift and agree in direction across the paired runs before the report calls it repeatable.
