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

<doc:AdaScriptLifetimeContracts> explains scoped storage, limit failures and
how to separate allocation cost from time spent in the garbage collector.
Count region resets in the frame that performed the work. Compare the same
visits, results and tick sequence on each backend.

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

## Keep numeric updates in one query loop

For example, register two components named `Position` and `Velocity` with
writable floating-point coordinates on `Position`. This system integrates a
per-step displacement. Its values are already in units per update.

```ada
@system(id: "game.move")
@access(read: [Velocity], write: [Position])
class Move {
    @query(Position, Velocity) var rows;

    func update(context) {
        for (var row in rows) {
            row.position.x += row.velocity.x;
            row.position.y += row.velocity.y;
        }
    }
}
```

In the unrestricted VM and newly compiled native exports, the compiler can send
the whole loop to the host once. Each prepared query resolves the field names to
column slots and accessors on first use. A reload or a different world gets its
own bindings. Normal filtering, write permissions, change ticks and statement
order still apply. Every store is visible to the next statement in the same row.

The optimized form is a top-level synchronous `for` in a system's `update`.
It supports copies between required floating-point fields and a single addition,
subtraction or multiplication per assignment. The left input is a field and
the right input may be a field or a numeric literal. Local component views
declared at the start of the loop are also supported. Keep them inside the row.

One numeric `if` without `else` can guard all assignments. The condition runs
once before the first assignment for each matching row. For example, the
following body moves only entities whose horizontal velocity is positive.

```ada
for (var row in rows) {
    if (row.velocity.x > 0.0) {
        row.position.x += row.velocity.x;
        row.position.y += row.velocity.y;
    }
}
```

The condition can compare a floating-point field to another such field or a
number using `<`, `<=`, `==`, `!=`, `>` or `>=`. Rows that fail the test
consume an iteration and keep their original component change ticks.
Other loops, including `if/else`, calls, nested traversals, optional field
access and more complex expressions, continue using the normal iterator.
For script-defined components the host checks the stored types before writing
any rows. A single mixed representation, such as an integer in a floating-point
column, keeps the entire loop on the ordinary path. Custom payload layouts also
use the iterator. The VM preserves method lookup when a script changes the
iterator or when a field or component alias shadows a bridge member.
The ordinary VM loop can pass its iterator token and `row.id` directly across
the bridge. Its body still executes in the VM, including branches and calls.
The compiler also keeps that path for oversized programs. Community execution
and deadline-instrumented tests retain their checkpoints. Native exports count
each attempted iteration against the existing execution budget. Rebuild an older
export to pick up the optimization.

To measure the bridge in a source checkout, use the bundled compiler and run
the following command in the engine root on a quiet machine.

```sh
ADAENGINE_PERF=1 swift test -c release -Xswiftc -enable-testing --no-parallel --filter NativeQuerySlotTests/tenThousandRows
```

The probe runs the same `QuerySlots.ada` system in the VM and as a native
fixture. It times the scheduler for 10,000 active entities after five warm-up
updates, prints the median and p95 of 41 updates, and checks the final values
plus inactive and unmatched controls. Entity setup and verification take place
outside the timed interval. Measure the actual systems in your game separately.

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
