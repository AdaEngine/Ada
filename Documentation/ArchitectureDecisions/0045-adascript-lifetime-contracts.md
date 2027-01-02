# ADR-0045. AdaScript lifetime contracts

**Status** Accepted on 2026-12-31. [Approved feature specification](../../specs/097-adascript-lifetime-contracts/spec.md), revision `345103de`.

**Implementation** Partial. Local VM and native code are under validation. This decision does not establish a release or a device performance guarantee.

## Context

A gameplay helper often needs to read a list, walk one query row or apply a calculation synchronously. A physics system may also need scratch data that a later system consumes in the same simulation frame. A level cache can live longer. These uses have different end points. Ordinary GC reachability cannot identify an ECS iteration boundary or an installed scene. Rewinding an entire native module would lose independent state.

## Decision

### Compile all active sources together

Declare read-only access in the parameter type as `value: @borrow T`. Declare a callable using `f: @noescape (Int) -> Int`. Both qualify the outermost parameter of a typed synchronous function or resolved method. Require a live, compatible argument, check forwarding and reject storage, retention, reflection and suspension of a loan or callable. Follow projections and aliases. A detached primitive has no remaining obligation. The owner retains normal write access, subject to the ECS schedule.

A callback can read live scoped data and update captured local scalars. It can execute zero or more times within the receiving call. The native backend supports a directly resolved function, an inline function literal and verified forwarding with a stack-bound invocation record. It does not expose a durable closure. The VM uses its normal synchronous call machinery.

Apply these rules across imports, restored libraries, activated source conditions, type checking modes and contract policies before stripping annotations. Under Off, optional preconditions, postconditions, purity and allocation diagnostics stay disabled. Lifetime errors remain blocking. A call whose safety cannot be established must carry a diagnostic with a repair. An enabled `@noAlloc` also sees regional construction, first use of a slot, growth and allocating callees.

### Give storage an explicit owner

Mark a plain class or one initialized variable with `@frame` or `@scene`. A class fixes the owner of every instance. Nested data and list buffers inherit the allocation domain. Support primitive values, nulls, lists and plain records with stored defaults. Disallow finalizers, native handles, maps, managed strings and edges between incompatible storage domains. Cycles within one domain are allowed.

A marked local initializer runs at each execution. A module or instance slot initializes on first access, including first replacement. Key a slot by world lifetime, module generation, frame or installation, declaration and, for an instance, receiver identity. Allocate the whole initializer before publication. Rewind an interrupted initialization and keep its failed value unreachable. A detached instance releases its slots. No slot participates in reflection, serialization, RPC or migration of persistent fields.

Use bounded pages for regional payloads. Validate an independent generation and location before each dereference. The VM keeps tokens outside ordinary GC tracing. The native runtime charges retained pages against the module budget and uses the same generation and bounds checks. Retire a domain by invalidating the generation and clearing its roots before making pages available for reuse. Separate logical live bytes, reserved capacity and process memory in diagnostics. Fail a request that does not fit. Never fall back to another owner.

### Connect retirement to simulation events

- Each outer scheduler run in a world establishes one frame. Nested startup, update, fixed steps and post-update share it. Test-world stepping groups startup and update. Join scheduled work and finish once on return, cancellation or error. Do not synthesize a frame during module loading.
- A scene belongs to the committed installation. Retire the outgoing installation before making a replacement observable. A loading request, failure or superseded request cannot cause retirement. Reinstalling the same path or using a factory still creates a fresh identity. The frame can remain open.
- Invalidate each ECS loan at its own advance or exit. Separate traversal cursors preserve outer loans during nested iteration. End bridge access at every entry boundary. A frame cannot extend a component loan.
- Block new entry during retirement. A synchronous in-flight call finishes under its owning identity. A detached receiver, a removed world and a stopped or successfully replaced module cannot bind a late callback to an incoming installation. A rejected candidate keeps the active generation intact.
- A scoped fault discards that call's deferred commands and quarantines the failing system or receiver. Component writes already applied remain observable. Unwinding a clean synchronous boundary after a region error or budget interruption preserves usable owners. Fatal VM failures remain terminal.

The governing ECS, bridge and lifecycle decisions remain [ADR-0002](0002-ada-script-ecs-query-api.md), [ADR-0004](0004-ada-script-world-capabilities.md), [ADR-0005](0005-scriptable-objects-and-coding.md), [ADR-0007](0007-ada-script-runtime-and-hot-reload.md), [ADR-0009](0009-adascript-runtime-configuration.md) and [ADR-0015](0015-adascript-async-tasks-and-coroutines.md).

## Compatibility and consequences

Scripts without these annotations keep their ordinary allocation policy. The native ABI advances to 4, with required contract version 1. Regenerate native modules and fixtures against matching headers. Fail incompatible artifacts with a rebuild diagnostic. The native runtime continues to operate without the VM. Native live code reload and general escaping closures remain outside this decision.

Scoped memory can reduce ordinary allocations or avoid native heap exhaustion. Checking identities, resolving slots, retaining pages, visiting a world boundary and evaluating a callback all have costs. Compare equivalent work with the [frozen benchmark](../../Benchmarks/AdaScriptLifetime/README.md) and publish the [measured comparison](../../specs/097-adascript-lifetime-contracts/comparison.md), including slower and inconclusive cases.

This decision leaves garbage collection in place. It introduces no manual free, ownership transfer, implicit promotion or ARC. The [gameplay guide](../../Sources/AdaScripting/AdaScripting.docc/AdaScriptLifetimeContracts.md) describes the author-facing rules.
