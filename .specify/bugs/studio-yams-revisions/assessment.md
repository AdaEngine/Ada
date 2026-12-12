# Bug Assessment — Studio uses stale AdaMCP after an update

- **Slug**: studio-yams-revisions
- **Created**: 2026-12-12
- **Source**: Pasted Windows install failure
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Reproduction

Run `python ada_tool.py install studio` with an environment cache from before
the Yams update and no explicit `ADA_MCP_LOCAL_PATH`. The current Studio requires
Yams at `3709e2865e029167c701fc5a8189560a0d855ddf`. The cached AdaMCP points to an
older revision that requires Yams at `fb676da`. SwiftPM rejects the graph.

## Cause and fix

`Context` restores saved settings into the build environment. Native dependency
preparation treats the restored AdaMCP path as a user override and skips the
helper that stages the revision pinned by Studio.

Re-run the existing AdaMCP preparation helper for normal source builds, including
when an older managed path exists. Preserve a nonempty override supplied by the
calling process. Cover both paths using persisted state in a temporary directory.
Verify the original Windows installation command after the fix.
