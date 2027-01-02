# Implementation tasks

## Setup

- [x] T001 Freeze the rule and scripts in `Benchmarks/AdaScriptTypedIR/{workload.ada,host.c,run.py}`, retain the original Gravity inputs and run the reference before touching the compiler. Record `baseline.md`.

## User story 1 — three equivalent builds

- [x] T002 [US1] Record behavioral Red on `Benchmarks/AdaScriptTypedIR/test_typed_ir.py` and `boundaries.c` using the real compiler, boundary cases and at least 10,000 tuples.
- [x] T003 [US1] Extract checked integer operations in `Sources/gravity-lang/src/compiler/gravity_aot_typed.h` and connect `gravity_aot.c`, `gravity_aot.h`, `gravity_aot_internal.h` and `src/cli/gravity.c` while preserving the original path.
- [x] T004 [US1] Emit equivalent C11 and LLVM bodies in `Sources/gravity-lang/tools/aot_build.py` and compile the companion into an opt-in archive.

## User story 3 — diagnosis

- [x] T005 [US3] Cover selection reasons, controls, bad inputs and failure publication in `test_typed_ir.py` and `aot_build.py`. Record Green and Refactor on the registered tests.

## User story 2 — comparison

- [x] T006 [US2] Run `Benchmarks/AdaScriptTypedIR/run.py`, check all samples, and publish paired estimates, build and size data, uncertainty and regressions in `comparison.md` and `results.json`.

## Delivery and review

- [x] T007 Update `Benchmarks/AdaScriptTypedIR/README.md`, `Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md` and `AdaScripting.md`. Execute the sample and documentation checks.
- [x] T008 Record VM and native compatibility, test evidence and convergence in `verification.md`. Hand off to the Ada review gate and a separate reviewer.

T001 precedes every compiler change. T002 precedes T003–T005. Measurements follow parity. Review and final verification follow implementation.
