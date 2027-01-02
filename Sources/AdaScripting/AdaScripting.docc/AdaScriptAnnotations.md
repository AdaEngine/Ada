# Ada Script Annotation Reference

Choose an annotation by the declaration it describes. Most annotation arguments are literals, identifiers or lists. Compile-time contracts also accept restricted Boolean expressions.
The same spelling can have different roles: `@component` declares a struct,
while `@component(required: true)` binds an existing component to a scriptable
instance.

## File type checking

`@strict` before the first declaration enables strict type checking for that
source file. It does not change runtime representation or require the rest of
the project to use static types. An explicit `Any` annotation keeps a value
dynamic inside a strict file. Project-wide strict checking is configured by
`build.adaScriptTypeChecking` in `.ada/project.json`.

## API availability and deprecation

Put `@available` or `@deprecated` on a free function, an instance method or
a static method. This helper belongs to a Studio tool.

```ada
class Inspector {
    @available(AdaStudio, 2.1, *)
    static func inspectSelection() { return "selection"; }

    @deprecated(message: "Use the selection API.", renamed: "inspectSelection")
    static func inspect() { return "legacy"; }
}

func label() {
    if #available(AdaStudio, 2.1, *) {
        return Inspector.inspectSelection();
    }
    return Inspector.inspect();
}
```

On Studio 2.1 the result is `selection`. An older host returns `legacy`.
The fallback still compiles and its call produces one warning at `inspect`.

```text
'inspect' is deprecated. Use the selection API. Renamed to 'inspectSelection'.
```

With an older target, this unguarded call fails in both dynamic and strict modes.

```ada
func brokenLabel() { return Inspector.inspectSelection(); }
```

Guard the call as above, give the caller an equal or higher requirement, or
choose a target that guarantees the version. Multiple `@available` attributes
require different subjects and every requirement must hold. The runtime also
checks entry through a callback or a dynamically typed receiver. The annotation
keeps the implementation in the module. Use a directive to remove it.

Use `@deprecated` alone for a simple warning. The optional `message:` and
`renamed:` arguments each accept a nonempty string. A rename is a suggestion
and leaves callers unchanged. Both attributes can appear on one declaration.

See <doc:AdaScriptConditionalCompilation> for the distinction between an Apple
deployment minimum, the running OS, the SDK and the active Studio release.

## Contracts on typed synchronous free functions

Place `@contracts` at file start under Auto. Use the independent project setting described in
<doc:AdaScriptLanguage> to check all files or turn off the checks. The compiler strips these annotations before execution.

- `@requires(health >= 0)` describes a caller obligation. Use parameter names.
- `@ensures(result <= health)` describes each normal return. Only postconditions can refer to `result`.
- `@pure` rejects known external state changes and effects. Keep entity updates in the owning system.
- `@noAlloc` checks construction in ordinary and scoped storage, possible list growth and first access to a scoped slot. It follows calls to helpers. It does not measure VM internals or garbage collection.

Repeat conditions to require all of them. Use integer and Boolean values, comparisons, Boolean operators
and safe addition or subtraction. Calls inside a condition are unsupported. Unknown values, overflow and
opaque helper effects can prevent verification. Read unverified warnings before relying on a rule.

## Lifetime contracts

| Placement | Effect |
| --- | --- |
| `values: @borrow [Int]` | Read-only access for the current call. A reference reached through the list inherits the loan. |
| `scale: @noescape (Int) -> Int` | Invoke a function synchronously without retaining it. |
| `@frame class Hit` or `@frame var pair = [2, 3]` | Allocate fresh data for this world frame. |
| `@scene class Score` or `@scene var totals = [0]` | Allocate data for the current scene installation. |

These annotations take no arguments. Off keeps lifetime checking enabled.
See <doc:AdaScriptLifetimeContracts> for placement rules and examples.

## Suspension policy

`@nonsendable` marks a class, struct, or enum whose values must not be captured
by an async task or delivered through an awaited result. A typed async
parameter or async method on a marked type is rejected while compiling;
untyped values are checked when the task is created. AdaEngine marks its
callback-scoped world, query, resource, and input bridge types the same way.
This is a suspension lifetime rule, separate from Swift's `Sendable` protocol.

```ada
@nonsendable
class TemporarySelection {}

// Invalid: the parameter cannot live in an async function.
async func inspect(selection: TemporarySelection) {}
```

## Systems and scheduling

| Annotation | Target | Effect |
| --- | --- | --- |
| `@system(scheduler: "update", id: "...")` | Class | Registers `update(context)` with an ECS scheduler. `scheduler` defaults to `update`; `id` defaults to the class name. |
| `@test` / `@test("name")` | Function | Declares a test with no parameters. See <doc:AdaScriptTesting>. |
| `@after(id: "...")` | System class | Runs after another system in the same module and scheduler. Repeatable. |
| `@before(id: "...")` | System class | Runs before another system in the same module and scheduler. Repeatable. |
| `@query(Component, with: Filter, without: Filter)` | Stored system property | Fetches one or more components. `with` and `without` filter without exposing a row field. |
| `@res` or `@res(optional: true)` | Typed system property | Binds an ECS resource during `update(context)`. Optional bindings support `available()`. |
| `@remote_commands(CommandType)` | Stored system property | Exposes received typed network commands. |

Every `@system` class defines `update(context)`, including a startup system.
`@system(scheduler: "startup")` runs when the world's default scheduler runner
first updates. It runs once for that runner's lifetime, before `preUpdate`,
`update`, and `postUpdate`. Restarting the world creates a new startup run.
`startupSystem` in project runtime settings selects an existing startup system
ID and places it first among the module's startup plans. It does not turn an
ordinary update system into a one-time callback.

```ada
@system(scheduler: "startup", id: "game.seed-world")
class SeedWorld {
    func update(context) {
        context.world.spawn([Transform()]);
    }
}
```

There is currently no `@init` function annotation. A class constructor
initializes its script instance when the module loads; it does not receive a
world context. Use a startup system for one-time world setup.

An unknown dependency ID, self-dependency, cross-scheduler dependency, or
cycle is rejected during module validation. Fetched query components reserve
write access conservatively; filter-only components do not. `@access(read: [...],
write: [...])` declares the components the dynamic `context.world.read`, `write`
and `has` calls may touch and adds them to the system's scheduler access;
`@exclusiveWorld` enables the immediate structural operations;
`@events(Name)` and `@eventWriter(Name)` bind event readers and writers. See
<doc:AdaScriptLanguage> for each form and <doc:AdaScriptECS> for row lifetime
and deferred structural changes.

## Data and attached behavior

| Annotation | Target | Effect |
| --- | --- | --- |
| `@component(id: "...")` | Struct | Declares a component with a stable ID. |
| `@resource(id: "...", autoInsert: true)` | Struct | Declares a resource; `autoInsert` defaults to `false`. |
| `@export` | Stored field | Gives a component or resource field a constant default, or makes a scriptable field persistent and inspectable. |
| `@scriptable(id: "...", version: 1, aliases: ["..."])` | Class | Registers per-entity behavior. `id` is required. |
| `@component(required: true)` | Typed scriptable property | Binds a component from the attached entity. `required` defaults to `false`. |
| `@res(optional: true)` | Typed scriptable property | Binds a resource. `optional` defaults to `false`. |

`@component` and `@resource` structs need at least one `@export` field. Their
fields use constant defaults. `@scriptable` export values are serialized in its
payload, while component and resource bindings are transient. A required
component is checked before `ready(context)`. Attachment calls `ready` once;
detachment calls `destroy` once. `update`, `fixedUpdate`, and `event` have
their own lifecycle callbacks.

```ada
@component(id: "game.health")
struct Health {
    @export var current = 100;
}

@scriptable(id: "game.player")
class Player {
    @export var speed = 8.0;
    @component(required: true) var transform: Transform;

    func ready(context) {}
    func update(context) {}
    func destroy(context) {}
}
```

SwiftPM targets generate native backing types through `AdaScriptBuildPlugin`.
AdaEditor can register supported runtime-defined component layouts in pure
AdaScript projects. A Swift component must be registered before the AdaScript
plugin resolves it. See <doc:AdaScriptLanguage> for more on scriptable objects.

## Multiplayer

| Annotation | Target | Effect |
| --- | --- | --- |
| `@network_command(id: "...", ...)` | Struct | Defines a typed command schema; every field needs `@network_field`. |
| `@rpc(id: "...", ...)` | Function or system method | Defines a typed command from tagged parameters. Write `;` or an empty body; the implementation is generated. |
| `@network_field(tag, mode: "state", interpolate: "none")` | Command or replicated field; RPC parameter | Gives a stable positive UInt16 wire tag. |
| `@replicated_component(id: "...", version: 1, authority: "host", visibility: "all_peers")` | Struct | Declares a replicated component; it already implies component behavior. |
| `@local` | Replicated component field | Keeps a field local rather than assigning it a wire tag. |

`@network_command` and `@rpc` accept `id`, `version`, `direction`, `delivery`,
`channel`, and `maximumPayloadSize`. Defaults are version `1`, direction
`peer_to_host`, delivery `reliable_ordered`, channel `command`, and maximum
payload size `65536` bytes. Directions are `peer_to_host`, `host_to_peer`, and
`bidirectional`; delivery is `reliable_ordered`, `unreliable`, or
`unreliable_sequenced`. `id` is required. Versions and payload limits are
positive integers.

For replicated components, authority is `host` or `any_peer`; supported
visibility is `all_peers`. Network fields accept mode `state`, `latest`, or
`initial_only` and interpolation `none`, `linear`, or `custom`. Wire tags are
unique within a declaration. A replicated field cannot also be `@local`.
`@remote_commands` receives a command; the runtime supplies authenticated
`message.source` separately from payload fields. Install the multiplayer
runtime plugin before registering network declarations.

```ada
@network_command(id: "game.input", delivery: "unreliable_sequenced")
struct PlayerInput {
    @network_field(1) var moveX = 0.0;
}

@system
class InputSystem {
    @remote_commands(PlayerInput) var inputs;

    func update(context) {
        for (var message in inputs) {
            var requestedMovement = message.value.moveX;
        }
    }
}
```

## Editor tools

| Annotation | Target | Effect |
| --- | --- | --- |
| `@tool(id: "...", ...)` | Class | Declares AdaEditor tool metadata; `id` is required. |

`@tool` accepts optional `name`, `version`, `api`, `platforms`, and
`permissions`. Defaults are a humanized class name, version `1.0.0`, API `1`,
platforms `["macos", "ipados"]`, and no permissions. The version has three
numeric components. Supported permissions are `clipboard.read`,
`clipboard.write`, `editor.documents.read`, `editor.documents.write`,
`workspace.read`, `workspace.write`, `network`, and `process`. A tool class
cannot combine `@tool` with another declaration annotation.

## Common mistakes

- `@query` must annotate a stored property in an `@system` class and fetch at
  least one component. `@with`, `@without`, `@changed`, and `@added` are not
  standalone annotations.
- System and scriptable `@res` bindings use `var name: Type;`. A scriptable
  `@component` binding uses the same typed property form.
- `@remote_commands` uses exactly one positional command type and an untyped
  `var name;` property.
- A class constructor, `ready(context)`, and a startup system have different
  lifetimes. Use the callback that matches the data being initialized.
- Borrowed contexts and component views expire after their callback.
