# Quick check

On Windows x86-64 prepare the [example](spec.md) with the native source builder. Build it normally, then request each of the [two experimental archive modes](contracts/native.md). Call damage with 20 and 7 through the module accessor and expect 13. Inspect the selection report and scalar source. The benchmark guide at `Benchmarks/AdaScriptTypedIR/README.md` will provide the frozen runs and replay commands.
