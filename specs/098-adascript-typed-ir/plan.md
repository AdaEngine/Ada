# Implementation plan — typed AdaScript AOT

## Summary

Freeze the ordinary compiler and a workload first. Compare the generic module A with typed C11 B and typed LLVM C. Both specializations replace arithmetic behind exactly the same checked native entry and use a separate object file without LTO. The control retains its natural optimization opportunities.

## Technical context

Swift prepares source and runs the existing AdaEngine world. Gravity's C compiler resolves declarations and emits the optional integer representation plus C glue. Its Python native build tool consumes that representation, generates one scalar companion, compiles both objects with Clang and archives them with llvm-ar. Experimental output targets Windows x86-64 native archives. Standard exports and runtime layouts are unchanged. See [research](research.md), [model](data-model.md), [CLI](contracts/native.md) and [usage](quickstart.md).

## Constitution check

The user approved revision `d9bc599d`. No change to ADR 0045, game syntax, Studio, VM, ownership or contract modes. Before and after design review, the feature stays within Gravity's native path with tests in the benchmark suite. Registration precedes edits. The compiler runs after the baseline and a behavioral Red. Publish measured costs even if the candidates regress.

## Project structure and ownership

- `Benchmarks/AdaScriptTypedIR/README.md`
- `Benchmarks/AdaScriptTypedIR/run.py`
- `Benchmarks/AdaScriptTypedIR/workload.ada`
- `Benchmarks/AdaScriptTypedIR/host.c`
- `Benchmarks/AdaScriptTypedIR/test_typed_ir.py`
- `Benchmarks/AdaScriptTypedIR/boundaries.c`
- `Sources/gravity-lang/src/cli/gravity.c`
- `Sources/gravity-lang/src/compiler/gravity_aot.c`
- `Sources/gravity-lang/src/compiler/gravity_aot.h`
- `Sources/gravity-lang/src/compiler/gravity_aot_internal.h`
- `Sources/gravity-lang/src/compiler/gravity_aot_typed.h`
- `Sources/gravity-lang/tools/aot_build.py`
- `Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md`
- `Sources/AdaScripting/AdaScripting.docc/AdaScripting.md`

The work item owns its spec, toolchain check, checklists, plan, research, model, contract, quickstart, analysis, tasks, baseline, comparison, measurement JSON and verification record. Build outputs and frozen inputs live in a separate local scratch directory. Reuse 097's engine driver, counters and independent frame oracle without editing its files.

## Implementation and measurement

1. Build a benchmark using a single authored module with a typed damage rule inside the existing frame workload. Reuse the archived release world driver and prepare tool, relink with new frame and chunks objects. Ensure a fresh reference compiler matches the workspace sources. Preserve all artifacts, commands, source hashes and old process samples. Use varying inputs from outside timed loops for the standalone test.
2. Assert selection and scalar calls through a compiled module using the real frontend, native tool and host. Add boundary and differential tests. Test invalid builds and unchanged outputs. Initially assert the missing opt-in behavior, then implement the typed path and rerun unchanged tests.
3. Build the two experimental archives and the ordinary post-change control. Check generated output and entry symbols. For each workload run 12 process blocks, two rounds of all six orders with a fixed seed. Use paired block medians, p95s and bootstrap confidence intervals. Check every frame, region teardown, integer edge cases and trace parity. Record build time and object code size. Use the same flags and linkage across typed variants.
4. Explain reproduction and selection in NativeAOT and link from AdaScripting Topics. Check the sample, DocC guides, offline index and the current native installation and VM suites.

## Complexity tracking

One integer representation and a single selection pass keep the two code generators consistent. The prototype deliberately accepts the cost of a separate function call in both specialized configurations. A three-way comparison isolates the impact of that choice from the generator comparison.

## AdaEngine validation

Use `python -m unittest discover -s Benchmarks/AdaScriptTypedIR -p test_typed_ir.py` through the registered TDD runner for Red, Green and Refactor. Run `python scripts/check-docc-guides.py`, `python Editor/scripts/update-offline-documentation.py --check` and focused AdaScripting tests via the toolchain. Inspect `preflight` and the selected content, Python, Swift, documentation and platform checks. Record unavailable hosts. Run convergence, review, independent Ada review including documentation and done verification. Provide the task-owned diff relative to initial sources, archived data and review report to the reviewer.
