# Desktop tool contract

## Declaration and consent

`Tools/<id>/plugin.json` version 3 selects one `@tool(api: 5, …)` source under `Sources/`. Source ZIPs contain AdaScript and UI resources only. A protocol 5 signed ZIP lists flat files and SHA-256 digests in `manifest.json`, signed by `manifest.sig`. A declaration gives named resources and narrows the matching tool permissions. IDs are local to the package. Reject duplicates, resource conflicts and unused privileges. Discovery and install may read, parse, compile and verify. They must never instantiate the tool or load executable code.

The host binds a reviewed revision to the current project and machine. A folder or local program slot has no value before the user picks it. Display the exact path and executable policy and explain OS rights before enabling. Replacing a file or release suspends the grant. Disable cancels the session. Activation registers a panel or service. Availability checks and pure data conversion are independent of consent.

## Calls and events

Use `editor.system`, `files`, `json`, `bytes`, `network`, `sockets`, `process`, `native` and `speech` on the editor context. The shared signature catalog supplies argument and result types, target and permission. Asynchronous operations return an opaque ticket. Commit jobs only after a successful action, service or event callback. `onSystemEvent(editor, event)` receives the original ticket, operation, status, payload and stable error information. Data may be fragmented. Apply backpressure and keep terminal outcomes distinct from empty data. Refuse unavailable, undeclared, expired, wrong-owner and over-quota requests. Never let a plugin supply an event callback target, OS handle, raw address or global process ID.

File operations name a granted root and relative path. Destructive operations require explicit access. Use byte offsets for reads, slices and fixed-width encoding. JSON distinguishes a successful null from invalid input. HTTP uses an approved method and endpoint per hop. A credential reference is bound to the reviewed origin. Socket grants include protocol, host, port and direction. Local cleartext endpoints require a literal loopback address. Programs take a declared slot and an argument vector. Cancel tears down owned work, including child processes.

## Signed extensions

Only a verified helper loads a native module. The adapter exposes a single versioned C interface with a declared function table. Validate signatures, type, nullable positions, byte length, mutability, ownership and destructor. References can round-trip to compatible calls. A view can only reduce the granted span or access. Explicit release consumes an owner exactly once. Drain dependent allocations before unloading and invalidate every reference on worker failure.

Speech requires a reviewed publisher and an explicit provider selection. Its only system privileges are the declared worker and a user-initiated stream. The package registers languages and sample format. The host supplies audio, accepts previews and one final result, and owns draft insertion. The script manages all [worker protocol](../../086-desktop-tinyasr/contracts/worker.md) details. No fallback from an invalid API 5 service to the installed protocol 4 speech implementation.
