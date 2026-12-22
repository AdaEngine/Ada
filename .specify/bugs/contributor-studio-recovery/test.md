# Studio contributor recovery verification

- **Result**: partial

GitHub Actions run 51104981514 reproduced the Editor analyzer timeout,
Studio test failures and missing project-recovery runtime command on main.
The final job report also showed Gravity compiler outputs in the worktree.

All 20 contributor profile tests passed. The workflow path predicate selected
the project-recovery recipe for the main change and for an isolated edit to
the recovery view model. The quick contributor profile passed.

The focused Studio run passed with 46 tests across nine suites, including
the recovery actions, MCP connection, animation, terminal and native export
checks. The opt-in real-scene profiler was skipped. The export test also
passed with a fresh Gravity checkout containing no compiler binary. That
checkout and the worktree's Gravity source directory stayed clean afterwards.

The full local publication check and GitHub-hosted replay remain pending.
