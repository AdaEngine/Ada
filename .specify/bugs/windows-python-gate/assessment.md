# Contributor gate blocks every Python push on Windows

- **Result**: in-contract

On Windows 11 with the pinned contribution tools, the publication profile of the pre-push hook blocks a
push that changes a Python file, independently of the change. A script without an owning test selects
every suite in its directory, and several of those suites cannot succeed on that host. The accepted
[contributor workflow](../../../Documentation/Designs/contributor-workflow.md) requires an unavailable
local check to be deferred only through a validated workflow/job mapping. Python suites had no way to
declare what they need, so no mapping could apply to them.

| Suite | Observed result | Cause |
| --- | --- | --- |
| `test_install_studio_macos.py` | blocked, all tests skipped | Needs macOS |
| `test_prepare_meshlet_lod.py` | blocked, all tests skipped | Needs the native `MeshletLOD` tool |
| `test_wesl_backend_artifacts.py`, `test_wesl_transpiler.py` | `KeyError` | Need a built `AdaShaderTranspilerTool`; nothing sets `ADAENGINE_TEST_WESL_TRANSPILER` |
| `test_windows_cli.py` | zero tests, exit code 5 | A smoke command for a staged distribution, named like a unittest suite |
| `test_build_studio_windows.py` | passes here, all skipped elsewhere (found in review) | Needs Windows and `swift` on PATH |
| `test_install_studio_windows.py` | two failures | Copies `sys.executable`, which in a virtual environment is a launcher that needs `pyvenv.cfg` |

During verification `test_contribution.py` also hung once: Git for Windows sets `core.fsmonitor=true` system-wide,
and a fixture repository's `git worktree add` left its monitor daemon and checkout running. The runner would
report that as a timeout and block the push.

No hosted job runs the meshlet or WESL suites, and the macOS `quality` job cannot run the Windows installer
suite. A mapping to an existing job would therefore claim coverage that does not happen.

## Remediation

- Let `.agents/validation.json` declare the host, environment variables and built tools a Python suite needs.
  An unmet suite is blocked in complete validation and deferred in publication to a named job.
- Add contributor-validation jobs that provide those prerequisites, run the suites through the runner, and
  are required by the contributor gate. Let the `quality` job delegate only those suites to them.
- Rename the Windows CLI smoke command so that it is not collected as a suite.
- Copy the base interpreter in the Windows installer tests.
