# Typed control flow delivery
Approved df2613a0. Keep Windows MSVC x64 native archives opt-in, with no change to ordinary C11, public ABI 4 or lifetime contracts. Use an isolated snapshot of the current checkout under .build-tools/llvm101/work for the contributor workflow because parallel Studio drafts changed during intake. Verify every destination before copying task files back.

## Implementation and validation
1. Benchmarks/AdaScriptTypedIR/flow.py extends the run.py build and frame oracle using flow_host.c and flow_workload.ada. Freeze current ordinary, LLVM and scalar controls and validate every trace before compiler edits.
2. Exercise real CLI builds through test_typed_ir.py and flow_checks.c with the registered unittest command. Capture Red for missing selections and calls. Cover budget edges, range arenas, nested jumps, typing, ordering and malformed programs.
3. Extend Sources/gravity-lang/src/compiler/gravity_aot_typed.h and gravity_aot.c with module selection and structured control and call records. Preserve the fast straight-line path. In tools/aot_build.py and tools/aot_flow.py verify records and lower to private LLVM and C11 bodies, with bounded inlining and retained-call controls. Keep the existing checked entry. Record Green and Refactor.
4. Replay A through D on the same host and inspect actual code. Publish results.json, comparison.md and verification.md here. Exercise the original arithmetic, lifetime, native and VM regressions.
5. Update Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md for both examples, budgets, ranges, modes and findings, verify its AdaScripting.md Topics entry and refresh Editor/Sources/AdaEditor/Assets/Documentation/catalog.json. Run DocC and offline checks. Include replay in the benchmark README. Converge, validate the full profile and seek independent review.

## Constitution
The approved subset uses one semantic representation and the existing runtime helpers. Review requires recorded TDD, docs and platform evidence. Keep unrelated failures visible and withhold Done on blockers.
