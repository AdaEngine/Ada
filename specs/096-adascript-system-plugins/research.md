# Design decisions for desktop plugin services

## Execute the package entry

The [Godot comparison](godot.md) distinguishes a reusable engine service from a plugin's own implementation. In Studio, `EditorStudioExtensionViewModel` currently preflights a panel by activating it. `EditorSpeechExtension` allows one reviewed scriptless payload. Neither is appropriate for a new service. Parse, type check and inventory API 5 before activation. Give both installers one inert declaration and one runtime. Retain the existing protocol 4 parsers only for compatibility. Editor pickers and prompts stay outside the script.

## Control authority at runtime

`AdaScriptToolRuntime` already serializes VM callbacks and stages panel changes. Extend its transaction to detached system requests and maintain resource ownership outside the VM. Remove optional ambient VM classes from restricted tools before imports. A language-server warning cannot confine execution. A generation-local object table avoids casting script numbers to pointers. Bound conversion separately from panel values because routing an Int64 through Double loses precision. Keep the existing callback time and instruction limits. Limit outstanding work and await delivery between reads.

## Authorize the effective target

The gallery policy already checks HTTPS origins, redirects, credentials and download receipts. Preserve that policy. Add literal loopback as its own target, a streaming consumer and explicitly directed sockets. Check endpoints before sending and connect to vetted addresses. Use [Schannel](https://learn.microsoft.com/en-us/windows/win32/secauthn/performing-authentication-using-schannel), [OpenSSL host verification](https://docs.openssl.org/3.5/man3/SSL_set1_host/) or Apple system trust for TLS. Reject redirects on raw [WebSocket](https://www.rfc-editor.org/rfc/rfc6455.html) connections. Avoid global proxy and credential state for local services.

Anchor filesystem work to opened roots. Use handle-relative operations on [Windows](https://learn.microsoft.com/en-us/windows/win32/api/winternl/nf-winternl-ntcreatefile) and a no-follow directory walk on [POSIX](https://man7.org/linux/man-pages/man2/openat2.2.html). A standardized path prefix cannot protect a name checked before it is opened. Use exclusive staging and same-directory publication. Refuse ambiguous paths and changes to unsaved documents.

## Isolate code with user privileges

The Windows process tree code shows how to assign a suspended child to a job before execution. Use process groups on POSIX. Restrict inherited handles, environment and arguments, drain separate pipes and retain the release lease through shutdown. For C++ use a verified module in a supervised helper with a versioned C table. This avoids arbitrary symbol calls, compiler-specific C++ layouts and exposing the host address space. A malicious program retains the user's OS rights. Consent must explain that fact.

## Keep the worker reusable

The existing TinyASR executable consumes the [framed protocol](../086-desktop-tinyasr/contracts/worker.md). Both platform inventories have matching local assets, so a migration proof can use test signatures and the original inference executables. The independent script owns language selection, worker requests, transcript reduction and finalization. Studio retains the generic speech interface, filter, microphone and draft checks. Validate the package without launching the worker. Use an injected trust policy only in isolated test stores. No production key or new binary release is needed for fixture checks.

## Validation constraints

The Windows checkout contains concurrent uncommitted work. Use an isolated snapshot of that tree for contribution accounting and register exact changes before editing. The system volume has more space for temporary compiler products than the checkout volume. Use pinned Swift, existing dependency objects where compatible and freshly compiled changed modules. Record the scope of focused runs separately from full package builds, hardware checks, live inference and rendered UI verification.
