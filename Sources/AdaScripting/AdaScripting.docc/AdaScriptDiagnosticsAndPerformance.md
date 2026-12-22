# Ada Script Diagnostics and Performance

Understand annotation, setup, and runtime failures and keep ECS work on the
native chunk path.

## Compilation diagnostics

``AdaScriptPlugin`` compiles the source and reads declaration metadata
without executing a `main()` manifest. Initialization throws
``AdaScriptError/compilation(_:)`` for syntax or semantic errors and
``AdaScriptError/invalidManifest(_:)`` for invalid AdaEngine annotations.

Examples include `@system` on a non-class declaration, duplicate system
identifiers, `@query` outside a system class, a query with no fetched
components, and a system class that cannot be initialized.

## Setup diagnostics

Native component identifiers are resolved during plugin setup so earlier
plugins can register game components. Unknown or ambiguous component names skip
the affected system and append a diagnostic.

## Runtime diagnostics

Runtime diagnostics include unknown component aliases, unknown fields,
unsupported values, invalid numeric conversions, and query capabilities used
outside their callback lifetime.

Inspect ``AdaScriptPlugin/diagnostics`` after setup and during development.
System `update(context)` callbacks are command-style; their return values are
ignored. Tests should assert observable ECS state and diagnostics.

## Performance model

Ada Script query execution traverses native archetypes and chunks. Component
columns are bound once per chunk, and field access advances a typed pointer by
row stride. A successful write mutates the component in place and updates its
change tick.

The hot path avoids arrays of matched entity identifiers, one Swift bridge
object per entity, repeated entity-location lookups, existential component
copies, and whole-component reinsertion.

The current embedded C runtime is globally shared and non-reentrant, so runtime entry remains
serialized. Scalability comes from native filtering, column iteration, cached
metadata, and narrow bridge calls rather than multiple concurrent VMs.

Benchmark scripting changes with multiple archetypes and chunks and compare
them with a typed Swift query. Validate semantics before drawing performance
conclusions.

## Write a rule with predictable memory use

Pass a component's scalar fields to a rule, then assign its result inside the query loop. Keep the borrowed row and its component views in the loop. Declare explicit access for opaque queries. A helper that receives a row can hide both reads and writes from the scheduler.

```ada
func damage(health: Int, amount: Int) -> Int {
    if (health <= 0) {
        return 0;
    }
    if (amount <= 0) {
        return health;
    }
    if (amount >= health) {
        return 0;
    }
    return health - amount;
}

@test("damage respects health bounds")
func damageBounds() {
    expectEqual(damage(5, 2), 3);
    expectEqual(damage(5, 7), 0);
    expectEqual(damage(5, -1), 5);
    expectEqual(damage(0, 1), 0);
}
```

An inner loop creating a new list per entity can trigger frequent garbage collection. Prefer scalar values for a scalar calculation. Reuse a scratch list only when no caller retains its previous contents. Zero collections in a sample do not establish zero allocations.

## Measure analysis separately from execution

With PowerShell 7, Swift, Clang, MSVC and the Windows SDK installed, run the following command from the AdaEngine checkout.

```powershell
pwsh -File Benchmarks/AdaScriptAuthoring/run.ps1
```

The runner writes host and toolchain details, fixture hashes, individual samples and a summary to a new directory under `.build-tools`. Each scenario runs in three batches with five warmups and 51 measurements per batch. Compare median and p95 milliseconds on the same host. The `shared` and `six` rows compare the same six schema products after checking equality. Native source preparation overlaps schema extraction. Do not sum those timings.

The VM rows measure a checked 100,000-iteration arithmetic loop. The GC columns show collections and cumulative collection time per invocation. Blank cells indicate unavailable metrics. These probes exclude peak memory, native code generation, the ECS bridge, frame time and model requests. Run the existing AdaScriptingBenchmarks on macOS or Linux to compare ECS iteration paths.
