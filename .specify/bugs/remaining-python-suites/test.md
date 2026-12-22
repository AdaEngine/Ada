# Verification

- **Result**: verified for the suites; the web profile keeps its own gaps (below)

## Red and Green

- `test_publication.py`: 3 failures and 7 errors before the change, 27 tests pass after it (runner TDD records).
- Review findings: a second cycle (1 failure, then 29 passes) makes a partial run import from the repository root.
  The suite guard now also counts `async` test methods; its new test failed before that one-line fix.
- The harness helpers got 6 tests that passed on the old code and pass after the change to `http.client`.

## Suites pass with their prerequisites

- Windows 11 (Python 3.12, NumPy 2.5.5, Pillow 12.3.0 and 13.0.0, boto3, moto, the Swift toolchain's `clang++`):
  both 3D suites and all five `test_dev_cloud.py` tests.
- Ubuntu 24.04.3 in WSL: the `linux-suites` command with the job's install steps, on a copy of the working tree.
  It exits 0 after 5, 4, 9 and 3 tests. `test_contribution.py` and `test_publication.py` pass there too.

## Original reproduction

`check --publication` on Windows, without the optional modules:

| Changed file | Result |
| --- | --- |
| `Tools/3DAssets/bake_sdf.py` | exit 0, both suites deferred to `linux-suites` |
| `Tools/Windows/build_worker.py` | exit 0, suite deferred to `linux-suites` |
| `Editor/script/validate_cloud_ai.py` | exit 0, owning suite passes |
| `Editor/WebUI/scripts/dev_storage.py` | four suites pass, `StorageTests` deferred; the web profile fails |

Complete task validation passes.

## Not verified

- The hosted `linux-suites` job has not run.
- The macOS failure that the `linux` requirement of the build worker predicts (`/tmp` resolves to `/private/tmp`)
  was derived from the code, not observed.
- `validate_cloud_ai.py` was not run end to end: it needs AIService, Billing, PostgreSQL and Redis.

## Outside this fix

- A change under `Editor/WebUI/` still cannot pass: `node scripts/build.mjs` needs panels built from the
  `adawebsite` repository, and `quality`, which receives the deferred `runtime-smoke`, has no recipe for it.
- Editing some files in these directories reports earlier findings. Ruff: `test_sdf.py`, `test_baked_gi.py`,
  `bake_gi.py`, `gi_transport.py`, `test_dev_cloud.py` and `dev-cloud.py`. Bandit: `test_dev_cloud.py`,
  `dev-cloud.py` and `test_build_worker.py`. This list covers only the files that were checked.
- `Editor/WebUI/scripts/dev-requirements.txt` keeps Pillow below 13, and 12.3.0 has known advisories.
