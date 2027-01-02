# Borrow data and reuse storage across a frame or scene

Keep a hit buffer alive through every physics step, give a helper read-only access and carry just the total into the next scene update.

## Choose a lifetime

Use these contracts in AdaScript files compiled for the embedded Gravity VM or native AOT. Start with a world running the normal simulation schedules. Install a scene through `SceneNavigator` before accessing scene data. The standard schedulers open and close frames automatically.

| What you need | What to write | When access ends |
| --- | --- | --- |
| Read an existing buffer without retaining it | `data: @borrow DamageBuffer` | When the function returns, or earlier if the original access ends |
| Run a calculation immediately | `read: @noescape () -> Int` | When the receiving function returns |
| Share temporary data across fixed steps | `@frame var tickDamage = [0]` | At the end of one simulation frame in this world |
| Keep a counter for the installed level | `@scene var level = LevelScore()` | When the host replaces or retires this installation |

The parameter attributes go **after the colon and before the type**. The storage attributes go before a class or a single initialized `var`. No project switch or file marker is required. Dynamic and strict projects enforce these rules even with **AdaScript contracts** set to **Off**. That setting still disables `@requires`, `@ensures`, `@pure` and `@noAlloc`.

Ordinary script objects keep their existing storage policy. On the VM the garbage collector still runs. No explicit release call is necessary.

## Lend a buffer to a calculation

Call `score()` during a system update. The class marker places every new `DamageBuffer` and its nested list in the current frame. The local `hits` inherits that lifetime.

```ada
@contracts

@frame
class DamageBuffer {
    var values = [0, 0];
}

func total(data: @borrow DamageBuffer) -> Int {
    return data.values[0] + data.values[1];
}

func twice(read: @noescape () -> Int) -> Int {
    return read() + read();
}

func adjusted(data: @borrow DamageBuffer, scale: @noescape (Int) -> Int) -> Int {
    return scale(total(data));
}

func score() -> Int {
    var hits = DamageBuffer();
    hits.values[0] = 2;
    hits.values[1] = 3;
    return twice(func() { return total(hits); });
}
```

Each read adds 2 and 3. The callback runs twice, so `score()` returns **10**. With the same buffer, `adjusted(hits, func(n) { return n * 3; })` returns **15**. The parameter contracts apply only to the call. The owner can still update the original buffer.

- A loan can refer to a class instance, a typed list such as `values: @borrow [Int]` or a component view. A local alias inherits read-only access, including fields and elements. You can forward it to another checked reader.
- A callback can be a named synchronous free function, an inline `func` or a forwarded `@noescape` parameter. The receiver can call it zero or more times. Arguments are `Int`, `Float` or `Bool`. The result is one of those types or `Void`. A callback can update a captured local number or read a borrowed buffer. Storing or scheduling the callback is an error.
- Use explicit types for every parameter and the result of a function or directly resolved method that declares either attribute. Keep the call synchronous.

## Share fixed-step damage

Put these declarations in one gameplay module. Run `fixedUpdate` for each physics step and `postUpdate` once after those steps. The module variable `tickDamage` is shared within the frame. The local `pair` is fresh on each visit.

```ada
@frame var tickDamage = [0];

@scene
class LevelScore {
    var points = 0;
}

@scene var level = LevelScore();

@system(scheduler: "fixedUpdate")
class CountHits {
    func update(context) {
        @frame var pair = [2, 3];
        tickDamage[0] = tickDamage[0] + pair[0] + pair[1];
    }
}

@system(scheduler: "postUpdate")
class ApplyHits {
    func update(context) {
        level.points = level.points + tickDamage[0];
    }
}
```

Read the two counters in `postUpdate` after `ApplyHits` runs. A frame with no physics still gets a new zeroed counter on first access.

| World frame | Fixed steps | Frame damage | Scene points |
| --- | ---: | ---: | ---: |
| 1 | 2 | 10 | 10 |
| 2 | 0 | 0 | 10 |
| 3 | 1 | 5 | 15 |
| 4, load failed | 1 | 5 | 20 |
| 5, replacement committed | 1 | 5 | 5 |

A top-level manual scheduler run counts as its own frame. Nested schedules in an outer run share one frame, including startup and all fixed steps. A paused world without a step opens none. Each world has its own counters.

A successful installation starts a new scene, even for the same path or a scene created by a factory. A pending, failed or superseded request leaves the current scene intact. A replacement during an open frame preserves frame data until that frame ends.

## Place a slot or make a fresh value

A marked module variable is a **slot**. Its initializer runs on the first read or write for that world, module generation and frame or scene. A stored slot on an `@system` or attached `@scriptable` also belongs to one instance. Removing the instance drops its slots. A successful script reload starts fresh slots. A rejected reload preserves the originals.

A local `@scene var` allocates a new value *each time execution reaches the declaration*. For a cache reused across updates, use a module or instance slot. Moving a marker onto an alias cannot change the lifetime of an existing value.

Start with a fresh plain data class or list literal. Use stored fields, numbers, booleans, `null` and nested data of the same lifetime. Lists support `count`, iteration, indexing, `push` and `pop`. A push returns the new count. A pop returns the removed element. Check the count before popping, keep indexes in range and finish iterating before changing a list's size.

Keep managed objects, strings, maps, native handles, inheritance and finalizers out of regional data. References cannot cross between frame, scene and ordinary storage. Copy individual numbers or booleans instead. Neither scoped slots nor borrowed references are save fields or network payloads.

## Repair an escaping component view

A query row expires on the next advance or when its iteration ends. The frame may continue for many more systems. Use `@access` to declare the query's normal access, even if a helper only reads.

Suppose the module declares this component.

```ada
@component(id: "lifetime.report")
struct LifetimeReport {
    @export var damage = 0;
    @export var points = 0;
    @export var calls = 0;
    @export var score = 0;
}
```

This helper fails with `lifetime.escape` because its result retains access to a component.

```ada
func keep(data: @borrow LifetimeReport) -> LifetimeReport {
    return data;
}
```

Return a detached score instead.

```ada
func readScore(data: @borrow LifetimeReport) -> Int {
    return data.score;
}
```

Inside the query loop, `var points = readScore(row.lifetimeReport);` copies the integer. Pass that number to a command, task or event. Look up fresh data on a later update. A suspended task cannot carry the row, the buffer or the callback across `await`.

## Diagnose cost and failure

Access outside a live frame or installed scene reports `lifetime.unavailable`. Fetch a fresh value after `lifetime.expired`. For `lifetime.budget`, compare requested and remaining bytes and reduce the working set. Retired pages may stay reserved for reuse. The runtime cannot silently spill scoped data onto the ordinary heap.

When a scoped system fails, the host discards pending structural commands from that call. Writes already made to components stay visible. A failed system or attached instance stays isolated until reload or an explicit development retry where available.

An enabled `@noAlloc` check counts construction, list growth and first access to a potentially uninitialized slot. Reading an already prepared loan is allowed. A callback alone gives no allocation guarantee.

### What the measurements show

Choose `@frame` for short-lived data when steady memory use matters. In a Windows release test with 120 actors, 1,120 updates used 28,776 bytes of native arena capacity with frame storage versus 10,752,032 bytes with ordinary fresh allocations. The VM collected once instead of 60 times. A combined workload completed 10,000 updates with 100 scene replacements under a 64 MiB native budget. The older build reached that limit on update 6,990.

The median AOT update fell from 0.217 to 0.209 ms. The VM update rose from 0.576 to 0.591 ms. Both differences were below the benchmark's repeatability threshold. These figures cover the ECS scheduler and scripted gameplay, with simulated fixed-step work and no rendering.

Small caches can cost more. The four-element scene cache used 4,152 bytes in AOT versus 128 bytes for the ordinary version. In the VM scenario with regular scene changes, update time rose 16% from 0.510 to 0.592 ms. Measure frame cleanup and scene installation separately on your target device. Use `@borrow` and `@noescape` for their access guarantees. They do not promise a faster frame.

Native exports need a matching compiler, runtime and regenerated module. Rebuild stale modules after the ABI change. The supported native callback form is the checked synchronous call above. General escaping closures remain outside the native subset.

## See Also

- <doc:AdaScriptLanguage>
- <doc:AdaScriptAnnotations>
- <doc:AdaScriptECS>
- <doc:AdaScriptDiagnosticsAndPerformance>
- <doc:NativeAOT>
