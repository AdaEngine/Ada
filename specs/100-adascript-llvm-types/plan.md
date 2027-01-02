# Native scalar types
Approved design ef7807cc, 2027-01-01. Windows x64 MSVC, Clang at O2, no LTO. Existing C entry and runtime stay authoritative. Keep the 098 CLI protocol and report file names. No package or ABI changes.

## Scope and sequence
1. Extend Benchmarks/AdaScriptTypedIR/run.py with a scalar case using scalar_host.c and scalar_workload.ada and reuse the world oracle. Freeze current ordinary and LLVM, the driver, tool identities and baseline traces before compiler changes. Run the prior integer input separately.
2. Red using test_typed_ir.py and scalar_checks.c through the real compiler, archive and export. Exercise mixed types, locals, assignments, conversion and comparison boundaries, malformed records and checked fallback.
3. In Sources/gravity-lang/src/compiler/gravity_aot_typed.h derive typed definitions by declaration identity and update gravity_aot.c to pass a result kind. In tools/aot_build.py verify records and emit equivalent C11 and LLVM. Run unchanged Green, simplify and run Refactor.
4. Replay balanced blocks and the old integer control. Verify prepared inputs, checksums, teardown, selections, scalar body output, intervals and size. Publish comparison.md, results.json and verification.md here.
5. Update Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md with both examples, selection, argument rules and measurement limits. Verify AdaScripting.md Topics and Editor/Sources/AdaEditor/Assets/Documentation/catalog.json. Run DocC and offline checks, original fixtures, VM and lifetime tests, contribution checks and independent review.
## Constitution
Existing 097 and 098 boundaries remain. One IR limits drift. Release measurements precede editing Gravity. Preserve unrelated work and keep failures visible.
