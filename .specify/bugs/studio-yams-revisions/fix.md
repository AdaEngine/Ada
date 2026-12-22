# Bug Fix — Refresh the pinned AdaMCP for Studio builds

The Studio source build now calls the existing AdaMCP staging helper whenever
the calling process supplies no nonempty `ADA_MCP_LOCAL_PATH`. The helper
reuses the current pinned package when already staged. The normal environment
save replaces the old managed path with the current one. An explicit local
checkout still takes precedence.

The regression runs the Windows installer in dry-run mode against real saved
state in a temporary directory, covering the stale managed path and a shell
override. The tooling guide documents the selection behavior.
