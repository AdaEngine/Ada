# ADR-0043 — AdaScript conditional compilation and versioned APIs

- Status: Accepted
- Date: 2026-12-31
- Implementation: Local implementation, [validation pending](../../specs/095-adascript-conditional-compilation/validation.md)

## Context

A library may be restored with the same lock into projects that use different SDKs.
The game's configuration, compilation destination and running device are independent
of the copy of Studio opening the project. Removing a debug branch during execution
would leave its literals in shipped assets and its declarations in generated layouts.

## Decision

[AdaScript conditional compilation](../../specs/095-adascript-conditional-compilation/spec.md)
defines the language. The compiler core evaluates file-local directive groups before
import resolution, analysis, metadata, discovery and backend selection. It preserves
active positions and rejects malformed groups as a unit. The effective invocation
takes precedence over target settings and operation defaults. A custom flag belongs
to the consuming project. It cannot replace `DEBUG`, `RELEASE` or a predicate name.

Single-target exports apply that selection to every script copy. A portable transfer
strips configuration-only branches and leaves device-dependent choices for the
recipient. Public transfers use Release. A source project intended for editing keeps
the author's text. Rebuild generated layouts when selection changes their schema.
Reject failed candidates before replacing an active generation.

An OS predicate reads the target during selection and the executing device at
runtime. An Apple version check admits other operating systems through `*`. Its
threshold uses the deployment floor during selection and the device release at
runtime. Product checks always require the named release. Studio is present only
for explicitly hosted tools, commands and service scripts. No predicate changes a
permission, an API level or a sandbox rule.

`@available` constrains free functions and methods. Check resolved uses in both
typing modes against build guarantees, enclosing requirements and path conditions.
Enforce the same rules on entry through a dynamic receiver or callback. A resolved
`@deprecated` use warns once and keeps its behavior. Attribute metadata alone
never removes an implementation.

## Consequences

The SDK and the running engine share a release identity. A mismatched or unknown
external SDK cannot borrow the release of the editor. Studio supplies its own
release metadata. The VM captures runtime facts at load and native code uses
immutable host facts. A guard has no per-frame version parsing cost.

A new library revision using this grammar requires a compatible compiler. Authors
can keep an earlier revision for older compilers. The import graph, source lock,
transactional reload and test-isolation contracts continue to apply.

## Related decisions

- [Modules and discovery](0001-ada-script-annotation-modules.md)
- [Hot reload](0007-ada-script-runtime-and-hot-reload.md)
- [Studio tools](0023-studio-tools-ui-panels.md)
- [Test isolation](0024-ada-script-testing.md)
