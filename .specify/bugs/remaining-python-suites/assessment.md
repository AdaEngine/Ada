# Python suites outside `script/` block publication on Windows

- **Result**: in-contract

Follow-up to [windows-python-gate](../windows-python-gate/assessment.md). The accepted
[contributor workflow](../../../Documentation/Designs/contributor-workflow.md) requires an unavailable local
check to be deferred only through a validated workflow/job mapping. These suites had none.

| Suite | Observed on Windows 11 | Cause |
| --- | --- | --- |
| `Tools/3DAssets/test_baked_gi.py`, `test_sdf.py` | `ModuleNotFoundError: numpy` | Need NumPy, Pillow and `clang++` or `g++` |
| `Editor/WebUI/scripts/test_dev_cloud.py` | 1 error in 5 tests | `StorageTests` needs `boto3` and `moto`; the other four do not |
| `Tools/Windows/test_build_worker.py` | all skipped, blocked | The cross-build worker runs on Linux |
| `Editor/script/test_cloud_ai.py` | no tests, exit code 5 | A harness for a local AIService and Billing, named like a suite |

Python modules had no requirement kind, and a requirement could only cover a whole suite.

No hosted job runs these suites. A dedicated job cannot use a complete `check` over them: a path under
`Editor/WebUI/` also selects the web profile, whose build needs panels from a repository CI cannot check out,
and several suite files carry earlier Ruff or Bandit findings.

## Remediation

- Add `modules` and alternative `commands` requirements, and `tests` to limit a requirement to named classes
  while the rest of the suite keeps running locally.
- Add `check --suites-only` for a job that owns suites, and a `linux-suites` job required by the contributor gate.
- Rename the harness to `validate_cloud_ai.py`, give its helpers an owning suite, and resolve the Bandit
  findings that the rename puts in scope.
