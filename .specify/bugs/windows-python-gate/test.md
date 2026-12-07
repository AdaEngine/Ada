# Verification

- **Result**: verified

Windows 11, interpreter `.build-tools/contribution-tools` (Python 3.12.14).

## Red and Green

- `test_publication.py`: 9 failures before the change, 18 tests pass after it (runner TDD records).
- Review findings: a second cycle (1 failure, 2 errors, then 18 passes) covers the `commands` requirement and
  `test_build_studio_windows.py`. The same cycle makes the CI guard check the gate's use of each job result.
- `test_install_studio_windows.py`: 2 of 8 failed with the virtual environment interpreter, all 8 pass after.
  The defect was in the test itself, so its file differs between the two runs.

The `core.fsmonitor` hang is intermittent and has no deterministic regression test. It was seen once, with the
fixture's daemon running; the repeated runs after the fix did not hang.

## Original reproduction

`check --publication` over this change selects every suite in `script/`. It exits 0: the macOS installer,
meshlet and two WESL suites are `deferred` with their job names and every other check passes.

Complete task validation with a built `AdaShaderTranspilerTool`, `MeshletLOD` and `MeshletScan` runs every
suite this host can run. Only the macOS installer suite remains blocked.

## Not verified

- The two new hosted jobs and the changed `quality` job have not run. This change selects every suite in
  `script/`, so `quality` is also the first check of those suites on macOS by this runner.
- The WESL suites have not been run on macOS, where `native-suites` runs them.
- `script/build_meshlet_tool.py` was not rerun; the meshlet checks used tools built earlier on this machine.

## Outside this fix

A publication check still cannot succeed on this host for a change that selects these suites: `Tools/3DAssets`
(NumPy), `Editor/WebUI/scripts/test_dev_cloud.py` (boto3, moto), `Tools/Windows/test_build_worker.py` (POSIX only)
and `Editor/script/test_cloud_ai.py` (a service harness with no unittest tests).
