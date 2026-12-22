# Windows Window Play implementation plan

Approved spec 034-isolate-windows-play, revision c99a1c9c.

## Session ownership
FR-001–003. The native AdaEditor project command starts the installed executable
with a Windows-only game role and a private parent-owned channel. The child
builds the saved project with the same project builder, prepares CSG, constructs
the existing runtime and toolbar and never starts the editor or network server.
A dedicated child handle and per-run request IDs fence exits and replies. Stop,
project teardown, EOF, timeouts and crashes clean up only this session.

## Tools and compatibility
FR-004,006. Forward incremental inspector snapshots, unsaved source overrides,
explicit capture and Play scenario requests. Preserve the existing hot reload
validator and frame metadata. Transfer image paths only. Keep the existing
Scene Play, Debug and embedded flows and exclude desktop transport from
iPadOS, iOS and Web. Scope to Editor/Sources/AdaEditor and its test suite.

## Evidence
FR-005, SC-001–004. Use Swift Testing against the production channel, staged
Windows launch, focus and exit tests including invalid and non-ASCII paths.
Check PID-specific PresentMon output against 60 FPS with and without GI at
1080p on a private Atrio copy. Record untested targets honestly. Update
StudioDebugging.md and AdaEngine.md Topics with a working launch and recovery
example. Check DocC links, build docs, run validation and independent review.
