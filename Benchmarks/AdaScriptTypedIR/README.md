# AdaScript typed native benchmark

Measure the same rule with the original generator (A), scalar C11 (B) and direct scalar LLVM IR (C). A fourth build checks that leaving the new choices off preserves the previous C source and observable behavior. The [approved scope](../../specs/098-adascript-typed-ir/spec.md) limits specialization to a straight-line integer expression. The [original results](../../specs/098-adascript-typed-ir/baseline.md) identify the archived compiler.

## Reproduce the experiment

Use Windows x86-64, Python 3.11+, the repository's Swift and Clang toolchain, llvm-ar, llvm-objdump and the MSVC SDK. Run `python ada_tool.py doctor --profile studio`. Prepare the [lifetime benchmark](../AdaScriptLifetime/README.md) release dependencies and a current compiled archive with a `C` directory, `prepare.exe` and recorded link command. Keep those dependencies fixed. The reference campaign reuses `.build-tools/lifetime097-ABC-3`. For a different local world archive add `--world PATH` to every run.

Use a fresh output directory for each campaign. Run the first command on the unchanged Gravity sources with this runner present. Run the remainder after introducing the experimental generators. Keep the same host, world archive and toolchain. Allow the comparison to run without parallel builds.

```powershell
python Benchmarks/AdaScriptTypedIR/run.py freeze --out .build-tools/typed-ir098
python -m unittest discover -s Benchmarks/AdaScriptTypedIR -p test_typed_ir.py
python Benchmarks/AdaScriptTypedIR/run.py build --out .build-tools/typed-ir098
python Benchmarks/AdaScriptTypedIR/run.py compare --out .build-tools/typed-ir098
```

`freeze` copies the production compiler sources, input and harness into `A`, builds the compiler, prepares the module, archives it and runs the reference twelve times. `build` does the same compilation for `control`, `B` and `C`. `compare` verifies build manifests, replays the ordinary export, runs two rounds of all six orders with a fixed seed and writes `results.json`. The process-level CSVs and logs stay under `baseline`, `default-check` and `comparison`. All hashes use SHA-256. A changed fixture or harness requires a fresh original run. The old CLI and game binaries can be replayed directly from the original directory.

## Checks and interpretation

- `host.c` calls the exported rule 100,000 times per sample with precomputed, changing argument pairs. It times the ABI call and sum, then checks the sum, budget and final context. Twelve warm-up samples precede 100 recorded samples.
- The [world driver](../AdaScriptLifetime/ecs.swift) times a scheduled CPU update. It verifies visits, each score and component change ticks outside the clock. Each actor uses its key and the update's tick count. The armor value is −1 to preserve the prior independent score oracle. The game allocates a frame list and record, reads both, then retires the frame. The 120 and 512 actor workloads use the same source. Each process runs 120 warm-ups and 1,000 recorded updates. No rendering, GPU work or presentation is included.
- Inspect `frame.selection.json`, `frame.scalar.c` or `frame.scalar.ll` in the candidate directories. Confirm the system calls the selected damage wrapper. Inspect the machine code with `llvm-objdump -dr` on each archive. The scalar bodies live in separate translation units in both B and C, so both pay the same call boundary. The original implementation retains its inline integer fast path.
- Each process contributes a median and p95. Compare those statistics inside each block. Report the median of the paired differences and ratios. A fixed-seed percentile bootstrap resamples the 12 paired ratios 20,000 times. An interval spanning zero is inconclusive. The three timed archive builds start with prepared input and include native compilation and archiving. They exclude the Swift world link and are descriptive only.

## Repeat with the order reversed

The reported campaign includes a second set of 12 blocks to check the first result. From the repository root run the following Python in a new interpreter after `compare`. Use the same `out` and `world` directories as the first run. Preserve the first sample set.

```python
import runpy

d = runpy.run_path("Benchmarks/AdaScriptTypedIR/run.py")
out, world = d["DEFAULT"], d["WORLD"]
for key in d["MODES"]:
    d["verify"](out / key)
first = d["read"](out / "results.json")
orders = [b["order"][::-1] for b in reversed(first["blocks"]) if b["case"] == "frame"]
blocks = d["measure"](out, world, "replication", orders)
estimate = d["estimate"]
second = {"measured": estimate(blocks), "blocks": blocks}
d["engine"].write_json(out / "replication.json", second)
```

For the combined estimates, concatenate both sets of blocks. Apply the same paired medians and bootstrap with 24 draws per resample. The [comparison](../../specs/098-adascript-typed-ir/comparison.md) distinguishes both campaigns and the extra check that averages the two byte-identical typed binaries within each block.

The original campaign is sealed. For an exact replay of that campaign use its archived driver. After measurement the development copy moved the two shared imports into a local loader to restore the Python import search path. All measurement and validation functions match the archived version. A fresh campaign uses its own runner hash.

## Scalar backend comparison

Run the following on the Windows setup above. Choose a fresh directory.
The freeze command runs against the integer-only 098 compiler with the new
benchmark driver present. Build and compare use the new compiler.

```powershell
python Benchmarks/AdaScriptTypedIR/run.py freeze --scalars --out .build-tools/llvm100/main
python -m unittest discover -s Benchmarks/AdaScriptTypedIR -p test_typed_ir.py
python Benchmarks/AdaScriptTypedIR/run.py build --scalars --out .build-tools/llvm100/main
python Benchmarks/AdaScriptTypedIR/run.py compare --scalars --out .build-tools/llvm100/main
```

In this mode A is frozen 098 LLVM. Its selection must include only the two
old integer rules. B is scalar C11 and C is scalar LLVM. Both must additionally
select `advance` and `canHit`. The ordinary pre-change and post-change C11
exports are separate controls. The prepared sources must match in every
build. The ordinary generated C must also match before and after.

The call test computes `attack + 0.5 - 0.5 * (2 * armor + 1)` through
`advance` with changing arguments. Its exact integer checksum equals the
original independent subtraction oracle. The scheduled update uses the
movement result and hit decision to choose whether to apply damage to every
actor. Both conditions should hold for the generated inputs. A wrong decision
changes the score. The original component, frame and region checks still apply.
The independent export tests include false conditions and negative movement.

To repeat the scalar campaign with reversed order, run the following Python
from the repository root after comparison. Use the same world archive.

```python
import runpy
from pathlib import Path

d = runpy.run_path("Benchmarks/AdaScriptTypedIR/run.py")
out = Path(".build-tools/llvm100/main").resolve()
first = d["read"](out / "results.json")
for key in first["build"]:
    d["verify"](out / key, scalars=True)
orders = [b["order"][::-1] for b in reversed(first["blocks"]) if b["case"] == "frame"]
blocks = d["measure"](out, d["WORLD"], "replication", orders)
estimate = d["estimate"]
d["engine"].write_json(out / "replication.json", {"measured": estimate(blocks), "blocks": blocks})
```

For the original integer regression control use `build_variant` without
`scalars` and replay the old and new LLVM builds with `measure`. Keep the
original input, executable manifests and world dependency directory fixed.

## Four-way control flow experiment (101)

Use the Windows x64 release environment and the same prepared 097 world
archive described above. Keep this runner and its inputs byte-identical.
Start with the 100 Gravity sources, including its original archive builder.
Use a fresh output directory. Freeze before changing Gravity, then build
and compare with the 101 compiler. Avoid concurrent tests during comparison.

```powershell
$bench = "Benchmarks/AdaScriptTypedIR/flow.py"
$out = ".build-tools/flow101"
$world = ".build-tools/lifetime097-ABC-3"
python $bench freeze --out $out --world $world
# Switch only the compiler and archive tools to 101.
python -m unittest discover -s Benchmarks/AdaScriptTypedIR -p test_typed_ir.py
python $bench build --out $out --world $world
python $bench compare --out $out --world $world
```

A is frozen LLVM. B is LLVM with typed branches, loops and calls and
`--inline off`. C enables automatic inlining. D uses the same policy with
typed C11. The ordinary builds are correctness controls. The old scalar
workload under `scalar/` is a separate regression control.

The changing-input test runs 100,000 exported calls per batch with zero
through eight ticks and checks the sum and total fuel. The world runs 0,
1, 2 and 8 ticks per actor in successive updates. It removes the initial
bonus to preserve the independent score oracle. Traversal, host calls,
temporary list and object creation and region teardown remain part of the
timed CPU update. Rendering and GPU presentation are outside the test.

The runner verifies manifests, prepared inputs and ordinary C output.
It shuffles all 24 orders with seed 101. Inspect `comparison/blocks.json`
and the CSVs alongside `results.json`. In a pair key the first variant is
the denominator, so AC is C relative to A. For LLVM relative to typed C11
use the original paired values in this order.

```python
import runpy
from pathlib import Path

d = runpy.run_path("Benchmarks/AdaScriptTypedIR/flow.py")
raw = Path(".build-tools/flow101/comparison/blocks.json")
read, estimate = d["read"], d["estimate"]
blocks = read(raw)
print(estimate(blocks, "DC"))
```

Check `frame.selection.json` against `llvm-objdump -dr frame.a` for each
build. Inspect the scalar caller, since the separately exported helper is
expected to survive. See `specs/101-adascript-llvm-flow/comparison.md` for
results and interpretation.
