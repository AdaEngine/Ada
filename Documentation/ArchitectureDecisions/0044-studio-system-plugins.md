# ADR-0044 — Desktop system plugins in AdaScript

- Status: Accepted
- Date: 2026-12-31
- Implementation: Local desktop implementation, pending platform acceptance

## Context

A developer needs to change an inference protocol, use the machine's installed tools or return memory from a private C++ library without rebuilding Studio. A source project may come from an unknown author. Loading it cannot authorize processes, network calls or filesystem access.

## Decision

[The approved design](../../specs/096-adascript-system-plugins/spec.md) sets the boundaries. Desktop Studio API 5 is a restricted tool context. The source manifest selects one AdaScript entry, host kinds and named resources. The script decides which requests to make and how to interpret the responses. Studio owns grant review, implementation of the resource families and the originating session. Discovery, signature verification, compilation and preview admit no plugin execution.

A version 3 source ZIP provides a panel or an explicit service action. Files, network peers, HTTP endpoints and user-selected executables have distinct rights. Each local grant binds the project, content and local selections. Revision changes require review. The callback commits its queued work on success. A ticket identifies the job in the originating VM until completion or retirement. Cancellation, revocation and replacement retire that authority.

On Windows and Linux x64 a signed protocol 5 archive can supply workers and C adapters. The publisher covers the exact manifest bytes and every payload digest. Studio verifies a declared adapter in a supervised child process. The child owns all addresses. The VM gets typed references and may narrow a sized buffer, round-trip it or release its owner. Helper failure expires references. Code in an executable or library has the user's OS rights.

A speech service requires a reviewed publisher and an explicit project selection. The host retains capture and draft editing. Its AdaScript adapter owns the worker protocol. Existing protocol 4 speech and animation packages keep their separate compatibility paths.

## Consequences

The compiler, runtime and language tools share one operation catalog. Game scripts, read-only AI handlers, generators and mobile hosts receive no new system access. A library that lacks a compatible table needs an adapter with a stable C ABI. An unavailable capability fails explicitly. Vendor-specific code and credentials stay outside the editor.

See the [author guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSystemPlugins.md) and [runnable packages](../../Editor/Documentation/Examples/StudioTools/README.md).
