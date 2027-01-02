# Feature Specification — AdaScript lifetime contracts

- **Work item** `097-adascript-lifetime-contracts` (feature)
- **Created** 2026-12-31
- **Status** Draft for human approval
- **Input** Let gameplay authors lend data for a read, pass a callback for immediate use, and allocate temporary objects for one simulation frame or one installed scene. Measure old Gravity before changing the language, then repeat the same workloads and report the differences. Defer ARC.

A physics system often needs a small buffer for several ticks. The score for the level must survive those ticks and the frames that follow. Neither value should become permanent game state. Authors choose a lifetime at the declaration. Existing scripts keep their current memory model.

| Form | Promise | Ends when |
| --- | --- | --- |
| `data: @borrow T` | The callee may read through this reference and pass a shorter read to another checked helper. | The call returns or the source becomes invalid, whichever comes first. |
| `read: @noescape () -> Int` | The callee may invoke this callback synchronously, zero or more times. It cannot keep it. | The call returns, including error exits. Captures keep their shorter limits. |
| `@frame` | A class instance or fresh value belongs to one world's current simulation frame. | The outer frame ends, after all its fixed ticks and later phases. |
| `@scene` | A class instance or fresh value belongs to one world and one installed scene. | That installation retires, including a successful reload of the same scene. |

Stopping a world or retiring its script module ends all its remaining lifetimes. No marker transfers ownership or grants additional rights to game data.

**How to review this proposal**

- [Walk through the two gameplay examples](#user-story-1---pass-data-and-a-callback-safely-p1) and [check what may escape](#functional-requirements).
- [Check the acceptance criteria](#measurable-outcomes) and [the boundaries between the compiler, Gravity and the game host](#what-changes-in-the-engine).
- [Review the required before-and-after experiment](#benchmark-first-then-change-gravity). The initial measurement must precede all production changes.

## Clarifications

### Session 2026-12-31

- Q: Where may an author choose frame or scene storage? → A: On a class and on a variable, including temporary lists.
- Q: What may a helper do through a borrowed parameter? → A: Read only, without saving a reference.
- Q: Which execution modes must support these declarations? → A: The interpreter and native AOT must give all four forms the same meaning.
- Q: What happens when project contracts are Off? → A: Always enforce lifetime safety. Off disables only the existing optional checks.
- Q: When does frame storage reset if physics runs multiple times? → A: Once at the end of the world's frame, including all fixed steps.
- The author proposed placing `@borrow` and `@noescape` directly before the parameter type. This revision uses that spelling. `@frame` and `@scene` still select storage on the class or variable declaration.
- The author requires a new benchmark and a completed run on the old version **before any language or runtime changes**. The second run and a quantified comparison are part of delivery.

## User Scenarios & Testing

### User Story 1 - Pass data and a callback safely (P1)

An author lends a damage buffer to a helper. Another helper calls a short calculation twice. The caller can keep the number. Neither helper can keep the buffer or the calculation after returning.

~~~ada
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
~~~

**Independent test.** Call `score()` in an active frame. Expect 10 and two callback invocations on both backends. Call a variant that skips the callback and verify zero invocations. With the same two hits, `adjusted(hits, func(n) { return n * 3; })` yields 15. Return a detached integer from an imported helper and use it after the call.

1. **Given** `total`, **when** it writes `data.values[0] = 0` or returns an alias of `data.values`, **then** compilation identifies the write or escape and the borrowed parameter.
2. **Given** `twice`, **when** its body saves `read` in a field, captures it for a task or forwards it to an unchecked function, **then** the build fails at that use, even if the task could finish immediately.
3. **Given** an ordinary list, **when** its owner edits it after the helper returns, **then** the edit is valid. Lending the list does not freeze the owner.

### User Story 2 - Share one frame's scratch data and keep level totals (P1)

An author wants each physics tick to contribute once and the result to be available after physics. The counters below are scoped module variables. Two systems in the same world and module see the same counters.

~~~ada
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
~~~

**Independent test.** Install a scene and supply deterministic fixed steps. Observe the values during `postUpdate` after `ApplyHits`. No scene change occurs within these measured frames.

| Frame | Fixed ticks | `tickDamage[0]` | `level.points` |
| --- | ---: | ---: | ---: |
| 1 | 2 | 10 | 10 |
| 2 | 0 | 0 | 10 |
| 3 | 1 | 5 | 15 |
| 4, after a failed load | 1 | 5 | 20 |
| 5, after a committed reload | 1 | 5 | 5 |

1. **Given** another world running the same module, **when** it ticks or stops, **then** it cannot read or reset either counter in this world.
2. **Given** a fresh `@scene var pair = [2, 3]` inside a function, **when** the function runs twice, **then** it constructs two lists. A local has no implicit cache. Move it to a scoped module or instance variable for reuse.
3. **Given** a pending load, **when** a newer request supersedes it, **then** only a successful installation can retire the active score. A pathless factory scene follows the same rule.

### User Story 3 - Keep invalid references out of a running game (P1)

A developer factors a calculation out of an entity loop. They need a precise explanation when a reference would survive its owner, including through another file or a callback.

**Independent test.** Pass a component view to a checked read helper inside a query. Use the resulting number in a deferred command. Try storing the view in that command, a scene list, a closure for later use and an ordinary property. Repeat through aliases and with contracts Off.

1. **Given** the valid read, **when** iteration advances, **then** the number remains usable. A previous row cannot silently become the next entity.
2. **Given** the invalid edits, **when** checking a draft, building, testing or exporting it, **then** each fails at its own source location. The last working game continues after a rejected reload.
3. **Given** a host with no active scene, **when** code first uses scene storage, **then** it reports the missing installation without allocating a permanent substitute.

### User Story 4 - Check the performance claim (P1)

The engine contributor needs to distinguish the cost paid by existing games from the benefit an author gets by adopting each contract.

**Independent test.** Freeze a runner, fixtures and expected results, run them against unchanged Gravity, and reproduce the old run from its archived inputs. After the change, compare the same script and the annotated equivalent using the protocol below.

1. **Given** no valid old run, **when** the contributor is ready to change the compiler or runtime, **then** that work waits for a successful baseline. A prior arithmetic probe alone cannot satisfy this requirement.
2. **Given** equivalent gameplay, **when** reviewing the result, **then** the reader sees absolute costs, deltas, variability, and any extra memory or slowdown. A wrong result, changed workload or missing comparable run cannot count as a speedup.

### Edge Cases

- A callback that throws, traps, times out or is cancelled expires its loans even if another script continues in the same frame.
- A scene may change in `postUpdate` while the frame is still active. The two lifetimes overlap. Neither may store a reference to the other.
- The first scene can be installed after systems are constructed. A paused world might have no simulation step. A test can run a scheduler directly.
- A stale handle can point to an address later reused by another allocation. Validate the original identity before inspecting storage.
- A single large frame or a long scene can fill its allocation budget. An arena retains discarded objects until reset. Reusing an existing buffer can use less memory.

## Requirements

### Functional Requirements

**Declarations and checks**

- **FR-001** Place the parameter name first, then a colon, then one lifetime attribute immediately before the explicit type. Use `data: @borrow DamageBuffer` or `values: @borrow [Int]` for a read and `read: @noescape () -> Int` for a synchronous callback. The attribute qualifies the entire parameter type for this call. It does not change the underlying class, list or function for other uses. Callers pass ordinary arguments.
  - In `scale: @noescape (Int, Int) -> Int` the parentheses belong to the function type. The attribute takes no arguments. Whitespace between tokens has no semantic effect. Interpret the callback's return arrow independently of the enclosing function's return arrow. Preserve parameter names, original ranges and the full signature in diagnostics, completions and imported declarations.
  - Permit these attributes only at the outermost parameter type of a synchronous typed free function or a directly resolved synchronous method. Reject attributes on a result, field, local type, nested element, call argument or declaration prefix. Reject stacked attributes, wrong kinds, missing types or results, defaults on a qualified parameter, variadics, async declarations and unresolved dispatch. Neither bare keyword syntax nor a prefix before the parameter name is an alias. Ordinary identifiers such as `func f(borrow: Int)` stay valid.
- **FR-002** All four forms explicitly opt into mandatory lifetime checks in dynamic and strict code, across files and restored libraries. They work with or without a file marker in Auto, Whole project and Off. Off still suppresses `@requires`, `@ensures`, `@pure` and `@noAlloc`. Preserve those existing contracts' syntax, enablement, compile-only behavior and treatment of uncertain facts. A script without the new forms keeps its ordinary storage policy and existing capability checks.
- **FR-003** Resolve the declaration and follow possible aliases across assignments, branches, loops, imports, calls, receivers, captures, fields, indexing and nested values. Use the shortest applicable lifetime on each path. Check callers and callees, including callers in unmarked files. Recheck dependents when a relevant body, binding, dependency or setting changes. If safety depends on an opaque effect, incomplete analysis, recursion without a proven summary, type erasure or dynamic dispatch, block that use. An optional contract warning never authorizes an unsafe operation.

**Loans and callbacks**

- **FR-004** A parameter of type `@borrow T` accepts a live, type-compatible class instance, list, or a resolved ECS component view of the stated component type. Permit synchronous reads, local read-only aliases, derived detached scalars and forwarding to another checked `@borrow`. A field or element that still refers to storage inherits the loan. Shorten it to the originating iteration, invocation or allocation if necessary. Reject writes through any such alias, including element updates, mutating methods and setters. Reject rebinding, returning the loan or embedding it in durable data. A borrow confers neither exclusive access nor purity. An owner may still mutate independently under the existing access rules.
- **FR-005** A parameter with `@noescape` accepts a directly resolved synchronous free function, an inline synchronous `func` literal or a checked forwarded `@noescape` parameter with matching signature. A signature has zero or more `Int`, `Float` or `Bool` arguments and one of those results or `Void`. Allow zero, one or repeated calls in program order. Check the body and every capture. An inline callback may read a captured loan or scoped value only while live. It can update a captured local scalar, with the change visible to its caller. Reject storage, identity inspection, rebinding, returning the callable and forwarding to anything that could retain it. General escaping closures and arbitrary indirect calls are outside this extension.
- **FR-006** Treat each engine invocation, RPC, lifecycle call and task resumption as a distinct loan boundary. A row and its component views expire by the next advance or exit of that iteration, including `break`, `continue` and errors. Nested traversals must preserve an outer loan or reject the conflicting traversal before advancing. Preserve scheduler read and write declarations, `@access` requirements, change ticks and deferred structural mutation. Use of a read-only loan cannot justify a write even with explicit write access.
- **FR-007** Reject carrying a loan, scoped reference or restricted callback into a task, promise, suspended frame, queued event, deferred command, UI action, exported field, save, RPC payload or retaining native call. This includes nested values and task creation before the first `await`. A detached scalar may cross. A later authorized synchronous entry can look up a fresh slot. Preserve `@nonsendable` and host lease checks. Guard indirect routes such as interpolation, implicit `_args` and `_func`, overloaded operators, reflection, bound methods, fibers and capture of `self`. Reject an unprovable path before it exposes the reference.

**Storage**

- **FR-008** Accept one of `@frame` or `@scene` without arguments on a plain script class, an initialized local `var`, a module `var` or a stored `var` of an `@system` or attached `@scriptable`. A marked class fixes the lifetime of every instance. An unmarked local can infer it from its constructor. Mark one variable at a time. Reject grouped declarations with a storage marker. Marked storage requires a fresh eligible constructor or list literal. A matching class and variable marker is valid. Reject conflicting, duplicate, uninitialized, static, computed, exported, replicated or persistent schema declarations. A marker on an existing alias cannot move, promote or clone its target.
- **FR-009** A local initializer runs each time execution reaches it. A scoped module variable is a shared slot per declaration, world, module generation and frame or scene identity. An instance slot additionally belongs to one attachment or system instance. Initialize these slots once at first access in a live scope, including first use by a writer. Slot initializers must be self-contained data constructors or literals with no application side effects. Prevent recursive initialization and partial publication. Dropping an instance drops its slots. A slot never exposes a raw pointer. An ordinary instance field cannot stand in for a scoped slot.
- **FR-010** Fresh nested literals and constructed data fields inherit their enclosing allocation's owner. Include headers, fields and backing buffers. Support `Int`, `Float`, `Bool`, `null`, plain script classes with stored data and lists of these values, including nested lists. A class with a fixed lifetime cannot be created inside a conflicting region. Ordinary constructor calls outside a marked initializer keep their own declared policy. Reject unsupported regional payloads, including maps, managed strings, inheritance, custom finalizers and native handles. Ordinary managed values keep their existing behavior.
  - Scoped lists support `[]`, literals, `count`, iteration, in-bounds reads and writes, `push(value)` returning the new count and `pop()` returning the removed value. Popping an empty list and invalid indexes fail without changing the list. Growing a list keeps its identity and every backing allocation in the original region. Failed growth preserves the previous contents. Prohibit structural changes during iteration and through loans. A removed reference keeps its original lifetime.
- **FR-011** The storage domain is one module generation in one world and one particular frame or scene installation. Only store a reference in the same live domain or its designated slots. A new assignment to a marked variable can replace its value with a fresh allocation of the same kind or a compatible non-borrowed alias from that domain. Reassignment never frees the old allocation early. Ordinary locals may alias for a shorter synchronous lifetime. Apart from construction, a function can only export a detached result from regional data. Reject returning a regional reference, even to a caller currently in the same frame. Allow cycles within one region. No reference edges between frame and scene, between distinct owners, or in either direction between regional payloads and ordinary managed objects. Type metadata may be held by the live module. Slot ownership and checked temporary loans are the only exceptions for access from outside a region. Copy individual detached scalars to share results. Reject implicit promotion, fallback allocation and attempts to bypass these rules through `Any` or an aggregate.
- **FR-012** When enabled, `@noAlloc` rejects explicit regional construction, operations that can grow storage, access to a potentially uninitialized slot and transitively allocating helpers. Reading a borrowed value already prepared by the caller is allowed. A callback's immediate use alone cannot establish allocation freedom or purity. Retain the existing conservative effect diagnostics for ordinary helpers. Neither a loan nor a region promises a GC-free frame.

**Examples of the storage rules**

| Operation | Result |
| --- | --- |
| `@frame var pair = [2, 3];` inside a loop | Fresh list on each iteration. All storage retires at frame end. |
| `var local = pair;` inside the same call | Alias with the original limit. A loan stays read-only. |
| `@scene var other = pair;` | Reject. An existing list cannot be moved by annotation. |
| `history.push(pair);` for a scene list and frame pair | Reject the cross-region reference. |
| `history.push(pair[0]);` for a numeric pair | Accept a detached integer if the destination allows mutation. |
| `return data.values;` from a borrowed helper | Reject and point to `data: @borrow DamageBuffer`. Return a number such as `data.values.count` instead. |
| `Tasks.start(later(read));` with an `@noescape` callable | Reject at capture, even if `later` has yet to suspend. |

**Lifecycle and failure**

- **FR-013** A frame covers the outer simulation scheduler run in one world. Nested startup, update, zero or more fixed steps, post-update and remaining nested phases share it. Distinct top-level manual runs each get their own frame, even at zero delta. A direct scheduler entry must honor the same rule. A test-world tick groups its startup and update into one logical frame, even where the [current test host](../../Sources/AdaScripting/AdaScriptTestWorld.swift) calls the two schedulers separately. A paused world without a step creates none. Worlds, including extracted or nested worlds, are isolated. A rendered image, thread, wall clock or physics tick does not identify a frame. Finish once after joined work, on success, error or cancellation.
- **FR-014** A scene begins when the host commits an installation, including the first, factory-created or same-path installation. Loading, failed or superseded requests, adding a prefab or changing the scene path string do not retire it. Finish the outgoing installation at the exclusive replacement boundary before exposing the incoming one. No scene handle survives the handoff. A still-open frame keeps its independent data until frame end. An outgoing callback must never observe the incoming scene through its old context.
- **FR-015** Mark retiring owners unavailable for new work. Cancel owned pending work, let authorized in-flight calls finish under their original identity, invalidate aliases and clear roots before making storage reusable. A late result or delayed destroy cannot rebind to a different owner. Apply this to successful module activation, scene replacement, detach, world or subworld removal, and plugin stop at the relevant scope. A failed hot reload leaves all old state intact. A successful one starts fresh slots while preserving permitted detached state. Native live code reload is outside this feature.
- **FR-016** Never invent a frame during module initialization, tooling or an unrelated host call. Never invent a scene for a scene-less world. Reject a statically impossible use at compile time. If availability depends on the host, fail at first access with a scoped diagnostic before allocation. Charge live and retained storage against finite host limits. On overflow, exhaustion or stale access, stop the offending invocation before an invalid access, with no silent heap spill, early arena reset or partial value. Keep other owners usable and respect existing failure isolation.
- **FR-017** Distinguish mutation through a loan, escaping a value, incompatible storage, unverified lifetime, unavailable scope, expired access and budget exhaustion. For each error report a stable reason, the attempted operation, source path and range, original declaration when known and a concrete repair. Identify the owner and phase for runtime failures. Draft tools, language service, play, test, build and export must agree. Release builds enforce the same safety. An unsupported runtime, stale compiled artifact or incomplete lifetime metadata requires a diagnostic and compatible rebuild.

**Performance evidence**

- **FR-018** The benchmark protocol below is a release requirement. Archive a valid old-version baseline before any production change. Preserve the runner, expected outputs, exact inputs and executable. After the change rerun the legacy and opt-in cases, validate equivalent results and disclose uncertainty, failures and regressions. Never infer speed from the number of collections.

### Key Entities

A **loan** is a read path with an origin and an end. A **non-escaping callback** is callable only during its receiving call. A **region** groups allocations retired together. A **slot** is a declaration that finds the current region's value on demand. A **generation** identifies a specific live owner even when names, paths or addresses repeat. A **benchmark case** fixes the work, observable result, timing boundary and variants before comparison.

## Success Criteria

### Measurable Outcomes

| ID | Evidence required for acceptance |
| --- | --- |
| SC-001 | Both examples produce the exact call counts and values above in interpreted and native execution. Verify zero-, one- and two-argument callbacks, whitespace variants, borrowed lists, combined signatures and imports. Reject misplaced attributes, `data: @noescape DamageBuffer` and `read: @borrow () -> Int` with a targeted correction. Old identifiers and ordinary storage remain valid. |
| SC-002 | In all six combinations of typing and contract policy, both compilers and draft analysis reject every statically unsafe fixture at the offending operation. Test host-dependent failures in each runtime separately. Compare diagnostic reasons and original UTF-16 ranges, including aliases, Unicode and indirect escapes. Optional clauses still obey their policy. |
| SC-003 | Exercise 0, 1 and 8 fixed steps, a paused world, two manual runs, nested traversal, first-use failure, two interleaved worlds and a same-frame scene switch. Observe exactly one retirement per opened frame and per committed outgoing installation, no reset from a failed request and no reused stale alias. |
| SC-004 | Repeat 10,000 frames and 100 successful scene replacements with one module and a fixed workload, plus failed loads, cancellation, timeout, detach, teardown and address reuse. Live bytes and roots for each retired region reach zero before reuse. Reserved storage stays bounded by the recorded limits. Force ordinary collection while scoped values are live. Verify no invalid access, double free or leak of retired storage under memory diagnostics. |
| SC-005 | Measure an exact-fit budget and one allocation over it. Exercise `push` through an alias, failed growth, `pop`, empty lists and nested lists. Only the oversized allocation fails the budget check. The failure contains the scope, requested size and remaining budget. The next valid owner runs correctly and no retired address is dereferenced. |
| SC-006 | The dated old run precedes production edits. Each supported comparison has the frozen inputs, matching outputs, raw samples, summary, variability and attributable deltas described below. Publish a result even when a case is unchanged or slower. No positive speed target is assumed. |
| SC-007 | The linked language guide is discoverable in the documentation, both examples execute as described and an invalid example diagnoses the documented escape. Validate actual build, player and export paths for claimed targets. |

## Assumptions

- These are proposed language and storage rules. The five answers above establish product choices. Syntax detail, slot placement, the initial data subset and measurement protocol remain subject to review.
- Ordinary VM objects continue to use garbage collection. Ordinary AOT storage keeps its current module lifetime. ARC, explicit `free` or `destroy` of script memory, move-only ownership, mutable loans, general callback types, automatic promotion, GC replacement and general ECS transactions are out of scope.
- This work adds no settings panel, memory inspector or new scheduler ordering primitive. Existing dependency declarations determine the order of systems. Data that must survive a reload belongs in a supported persistent schema.

## AdaEngine Design

### What changes in the engine

| Boundary | Current behavior and required change |
| --- | --- |
| Compiler and tooling | [Contract analysis](../../Sources/AdaScriptCompilerCore/AdaScriptContracts.swift) can skip Off and [lowering](../../Sources/AdaScriptCompilerCore/AdaScriptTypeAnnotationLowerer.swift) erases optional clauses. AdaScriptCompilerCore must resolve lifetime facts before erasure and retain storage and call semantics through both compilation routes. A token search alone cannot prove non-escape. Share source identities and findings with the annotation catalog, language service, build plugin, editor drafts, tests and exports. |
| Parameter grammar | The [AdaScript parser](../../Sources/AdaScriptCompilerCore/AdaScriptSyntaxParser.swift) currently treats parentheses following an annotation as its arguments. The [Gravity parser](../../Sources/gravity-lang/src/compiler/gravity_parser.c) expects an identifier after the colon. The new parameter-type position must distinguish these attributes from declaration annotations and retain the callback signature until both call and capture checks finish. Earlier syntax and unrelated annotations keep their meaning. |
| Gravity VM | [Collection](../../Sources/gravity-lang/src/runtime/gravity_vm.c) traces roots and sweeps managed objects. Exclude region-owned payloads and backing stores from ordinary sweep and its allocation trigger. Preserve live class metadata and existing roots. A collector or diagnostic must never follow an expired temporary. Release or reuse storage as a group without an object-by-object finalizer pass. |
| Gravity AOT | The [C emitter](../../Sources/gravity-lang/src/compiler/gravity_aot.c) currently rejects local declaration attributes, general module variables, closures and indirect calls. [NativeModule](../../Sources/gravity-lang/binding/GravityAOT/NativeModule.swift) retains C allocations until destruction. The [native list](../../Sources/gravity-lang/src/shared/gravity_aot_objects.h) currently has a fixed item count. Support scoped slots, reusable storage, scoped list growth and the restricted direct `@noescape` forms in generated code. Keep unmarked module storage and detached host operations intact. Do not select the VM to satisfy an AOT test. Version incompatible metadata or ABI changes and reject mismatches before execution. |
| World and scheduler | [AdaECS](../../Sources/AdaECS/Scheduler.swift) and [AdaApp](../../Sources/AdaApp/MainScheduler.swift) own outer execution and nested phases. AdaScripting binds the current world, module and region to authorized entries. Include scoped module-slot reads and writes in scheduling conflicts, including accesses via helpers. Serialize conservatively if necessary. Access to the same mutable slot must be race-free. Authors specify ordering for same-phase dependencies. Lending a component must not create one extra wrapper per row. |
| Scene and host | [SceneNavigator](../../Sources/AdaScene/SceneNavigator.swift) increments request generation before loading and can install a factory scene without a path. Host installation identity must be distinct from both. The [VM plugin](../../Sources/AdaScripting/AnnotatedGravityScriptPlugin.swift) recreates systems on replacement while the [native plugin](../../Sources/AdaScripting/AdaScriptNativePlugin.swift) cancels tasks and can keep instances. Use explicit retirement for slots in both. Constructors, weak references and finalization alone cannot enforce the boundary. |

The runtime owns allocation and invalidation. The compiler proves legal uses. A trusted bridge may carry a short-lived access only when its descriptor specifies the lifetime and permitted operations. Validate identity, generation and bounds before dereference, including native decoding, GC tracing and host callbacks. Keep identity data valid independently of freed payloads. Recycling an address, counter wrap or a hash collision cannot restore access. A module slot denotes a lookup in the current world. It cannot become a permanently retained VM global or native pointer.

Keep per-frame and per-scene limits finite, lazy and visible in benchmark metadata. Include alignment, list backing storage, retained capacity and nested allocations. Respect stricter host limits and the existing native module limit (64 MiB by default). Unused regions reserve no payload. Track used and reserved bytes separately. Allocation failure cannot bypass community execution limits or native fuel. Reclaim failed initialization without exposing a half-built slot.

### Compatibility with existing decisions

- Preserve [query access](../../Documentation/ArchitectureDecisions/0002-ada-script-ecs-query-api.md), [callback capabilities](../../Documentation/ArchitectureDecisions/0004-ada-script-world-capabilities.md), [detached scriptable state](../../Documentation/ArchitectureDecisions/0005-scriptable-objects-and-coding.md), [reload and failure isolation](../../Documentation/ArchitectureDecisions/0007-ada-script-runtime-and-hot-reload.md), [runtime setup order](../../Documentation/ArchitectureDecisions/0009-adascript-runtime-configuration.md) and [task ownership](../../Documentation/ArchitectureDecisions/0015-adascript-async-tasks-and-coroutines.md). A slot must never serialize through an owner or let a command keep raw storage.
- The [earlier contracts proposal](../049-adascript-portable-contracts/spec.md) specifies optional, erased checks and nonblocking uncertainty. The new forms share its diagnostics and source analysis. They express mandatory parameter and storage semantics. Erasing them under Off or trusting an unverified effect would violate the requested lifetimes. Keep the earlier clauses inert under Off. Do not change project settings to compile a script.
- Existing runtime coverage has gaps. A reused query cursor can change rows while a callback is still active. The [VM suspension policy](../../Sources/AdaScripting/AdaScriptSuspensionPolicy.swift) alone cannot establish that an arbitrary containing object is safe. Invocation-level command discard on a trap is required by ADR-0007 and must be demonstrated on the affected paths. Previously applied component writes remain visible. Preserve these distinctions in tests.
- Reject extending a single callback lease to a frame, using a scene path as an identity, resetting the whole native module or silently allocating on the ordinary heap. Each loses either valid state, memory isolation or predictable cleanup. Record the approved cross-runtime ownership decision in a new ADR and update the decision index without rewriting historic decisions.

### Benchmark first, then change Gravity

**The order is mandatory.** After design approval and the required planning gates, the first deliverable is the benchmark. Freeze and run it against the current language and runtime **before editing any production compiler, Gravity VM, native emitter, allocator, scheduler or bridge code for this feature**. Only a validated baseline permits work on the new behavior. Retain the A0 report and input hashes with a dated record that the compared production inputs are still unchanged when the baseline closes. The later comparison must cite this record. Test instrumentation belongs in the harness or external probes and must work on the old version. Use the same instrumentation on both sides.

| Run | Runtime | Authored input | What it establishes |
| --- | --- | --- | --- |
| A0 | Frozen old build, before changes | Legacy cases | Original behavior, cost, noise and capacity limits |
| A | Same archived old build replayed during comparison | Exact A0 sources | Reproducibility and machine drift |
| B | New build | Byte-identical A0 sources | Overhead or benefit for projects that change nothing |
| C | Same new build as B | Matching cases with the new forms | Incremental benefit or cost of adopting each contract |

**Freeze the experiment.** Keep a dated, immutable manifest with the actual source snapshot, including local modifications and dependency overrides, revision, content hashes, build commands, binaries, runtime selection, harness and fixture hashes, expected results, seeds, clock, GC thresholds and allocation budget, memory limits, compiler versions, optimization flags, OS, CPU and power mode. A Git revision and a dirty flag cannot reproduce local edits. Record the legacy sources and proposed annotated variants separately. Never feed new syntax to the old compiler. Keep only the relevant source inputs and an allowlist of environmental facts. Preserve the old executable and its dependencies outside shared incremental build outputs.

**Cases.** Run each backend separately. Keep iteration counts, data layout, visits, call counts, update order and output checks fixed within each comparison. Exercise each feature alone before combining them.

| Case | Legacy work and opt-in change | Correctness check |
| --- | --- | --- |
| Arithmetic controls | Reproduce the [VM probe](../../Benchmarks/AdaScriptAuthoring/vm.c) with 100,000 iterations of scalar arithmetic, a fresh pair and a reused pair. Add `@frame` to the fresh pair in a frame-aware fixture. Never compare a different algorithm as the contract speedup. | Each sum is 5,000,050,000. Confirm the same number of iterations. |
| Read helper | Pass the same data to a normal helper, then add `@borrow` before the parameter type. Include real component reads across multiple chunks and archetypes. | Same visited IDs, field totals, writes and change ticks. |
| Immediate callback | Invoke a calculation twice with a captured read. Compare the old VM closure with a callback passed to an `@noescape` parameter. Old AOT lacks this call form. Keep a direct-call reference on AOT for context only. | Same result and invocation count, including a zero-call case. No old AOT closure speedup claim. |
| Frame workload | Run a deterministic gameplay system with 120 actors and a separate multi-chunk workload. Allocate fresh pairs and data objects each update. Change only storage markers. Keep a separate reused-buffer control. | Per-frame checksum, fixed ticks and final component state match. Include frame reset in elapsed time. |
| Scene workload | Maintain a cache across updates, replace it at an explicit scene boundary on old code and use a scene slot on new code. Keep one world and module alive. Include successful, failed and superseded loads. | Same observed cache values and install count. Time replacement and cleanup separately from steady frames. Include the same fixed-size cache case in all variants and a separate scoped list-growth stress case. |
| Combined and long run | Use the same simulation with all four forms, plus untouched legacy gameplay. Run the SC-004 stress case under identical caps. | Record results, completed frames, peak storage, first limit failure if any and teardown state. |

Predeclare every necessary source difference. For unsupported legacy syntax, keep a functionally equivalent control where possible, label any extra work and report an unavailable direct comparison honestly. A new-only example provides behavior evidence only. For a limited old AOT heap, size the matched timing interval to finish on both versions before freezing. Keep a separate uninterrupted capacity test. Never restart a module mid-sample to hide exhaustion or compare timings over different amounts of completed work.

**Sampling and reporting.** Use optimized builds, isolated serial processes on the same host and stable inputs. Separate compilation and startup from steady execution. Keep setup and verification outside timing, with all scheduled cleanup inside. Capture counters in matching diagnostic passes when instrumentation would distort timings.

- For A0 and every timed variant, use at least three fresh processes with five warmups and 51 recorded invocations per microbenchmark in each. For gameplay use six independent runs with 120 warmup frames and 1,000 measured frames per run. Use the same fixed-step trace, including zero and multiple steps. Rotate A, B and C through all six orders for the final gameplay comparison. For repeatable scene timing use at least 100 committed replacements per variant.
- Reject incorrect checksums, skipped visits, wrong backends, unexpected diagnostics or missing samples. Verify this by deliberately corrupting an expected result on the old runner. Retain the failed evidence separately. If the harness, oracle or workload changes, invalidate affected comparisons, rerun the frozen old version first and preserve both revisions. A missing original pre-change run cannot be repaired by relabelling a later measurement. If a necessary metric cannot be collected, record the limitation and withhold the corresponding claim.
- Report median and p95 time for each case, p99 and worst full simulation frame, per-run spread, collection count, cumulative GC time, individual pause distribution and maximum, allocation counts and bytes, region usage, reserved capacity, reset cost, peak process memory and retained memory after teardown. Distinguish VM-managed objects, native allocator calls, arena allocations and process memory. AOT GC is inapplicable. Mark missing counters with reasons. Zero collections do not imply zero allocations.
- Retain raw per-run samples, command logs, manifests and a human-readable report. Show A0 versus A drift, A versus B compatibility cost, B versus C adoption effect and A versus C total effect for every comparable case. For metrics where smaller values are better, report absolute differences and `100 × (old − new) / old` as percent saved. When the denominator is zero give only absolute change. For each timed case show the median of run summaries and their minimum and maximum. Pair final runs by block. For a metric available in A0, use the larger of its A0 run range and the absolute drift between the A0 and A medians as the noise threshold. Treat inconsistent paired direction or an absolute median change no larger than this threshold as inconclusive. This conservative rule describes repeatability on the measured host. Include negative results and memory tradeoffs. Do not extrapolate microbenchmark gains to frame rate.

The [existing Windows probe](../../Benchmarks/AdaScriptAuthoring/run.ps1) times a VM invocation and cumulative collections. The [ECS suite](../../Benchmarks/AdaScriptingBenchmarks/AdaScriptingBenchmarks.swift) is opt-in on macOS and Linux. Neither alone covers this experiment. Include an executable Windows gameplay path and native host evidence. An earlier unpaired probe is background only. Link the comparison and reproducible commands from this work item alongside the implementation evidence.

### Platforms and user documentation

Require the same language fixtures in VM and compiled native execution. Exercise the actual editor, CLI, embedded and exported paths that accept AdaScript. Verify Windows, macOS and Linux hosts, applicable Apple mobile, Android and browser/WASM players on their own targets. Use the actual runtime marker and executed behavior to establish backend identity. Check native C memory safety under sanitizers on supported hosts, including early exits, GC pressure, teardown and reuse. Check bounded behavior and stale access in a browser. Report missing environments explicitly. Compare speed only within a matching host and backend.

Ship a gameplay author guide at `Sources/AdaScripting/AdaScripting.docc/AdaScriptLifetimeContracts.md`, linked from Essentials in [AdaScripting.md](../../Sources/AdaScripting/AdaScripting.docc/AdaScripting.md). Cross-link [Language](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLanguage.md), [Annotations](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptAnnotations.md), [ECS](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptECS.md), [Diagnostics and Performance](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptDiagnosticsAndPerformance.md) and [Native AOT](../../Sources/AdaScripting/AdaScripting.docc/Guides/NativeAOT.md). Explain parameter type attributes versus class and variable markers, prerequisites, scoped slots versus local allocation, the Off exception, lifetime limits, supported targets, measured costs and a repair that copies a scalar instead of retaining a row.

Execute both guide examples, the failed escape and its correction on the production paths. Check DocC build, topics, links, `python scripts/check-docc-guides.py` and applicable Studio offline navigation with `python Editor/scripts/update-offline-documentation.py --check`. Update generated navigation only through the owning generator.
