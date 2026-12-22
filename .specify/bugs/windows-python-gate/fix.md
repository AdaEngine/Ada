# Fix

- `python_suite_requirements` in `.agents/validation.json` declares the host, environment variables, commands
  and built tools of a suite. `script/contribution/profiles.py` blocks an unmet suite with the missing item in its reason.
- `script/contribution/publication.py` maps such a suite to CI by its path, so publication defers it to the
  named job. A suite whose requirements are met runs locally and its failure blocks the push.
- `.github/workflows/contributor-validation.yml` adds `windows-suites` and `native-suites`, both required by the
  contributor gate. `quality` runs `check --delegate-host-suites`, which defers only the declared suites.
- `script/test_windows_cli.py` is now `script/validate_windows_cli.py`. It defined no tests and nothing called it.
- `script/test_install_studio_windows.py` relocates the base interpreter instead of the virtual environment launcher.
- The contributor test fixtures disable `core.fsmonitor` in their temporary repositories.

Complete validation (`run --stage review`) still reports an unmet suite as blocked.
