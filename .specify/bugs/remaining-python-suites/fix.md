# Fix

- `python_suite_requirements` accepts `modules`, alternative commands (a nested list), and `tests`, which limits
  a requirement to the named classes. `script/contribution/partial_suite.py` runs the rest of such a suite and
  fails when a named class no longer exists.
- Declared: NumPy, Pillow and a C++ compiler for the 3D bakers; `boto3` and `moto` for `StorageTests` only;
  a Linux host for the cross-build worker, whose path expectations are those of the Linux file system.
- `check --suites-only` runs the selected Python suites and nothing else. Its report cannot close a task and is
  not reused by the pre-push hook.
- `contributor-validation.yml` adds `linux-suites`, required by the contributor gate. It installs the declared
  modules and runs the four suites.
- `Editor/script/test_cloud_ai.py` is now `validate_cloud_ai.py`, with `test_validate_cloud_ai.py` as its owning
  suite. Its requests use `http.client`, which opens only HTTP, and its default build directories moved from
  `/tmp` into the repository's `.build-tools`. A build left in the old `/tmp` locations needs
  `AI_TEST_BUILD_PATH` and `ADA_EDITOR_AI_TEST_BUILD_PATH`.
