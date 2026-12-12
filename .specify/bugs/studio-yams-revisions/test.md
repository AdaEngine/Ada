# Bug Verification — Studio source installation on Windows

## Result

- **Result**: verified

Before the fix, the Windows release installer exited with code 1. SwiftPM
reported incompatible Yams requirements
`3709e2865e029167c701fc5a8189560a0d855ddf` and `fb676da`.

After the fix, the same source installation using existing SwiftPM scratch
state succeeded on Windows x64 with Swift 6.3.1. The installer used a separate
validation destination and skipped shortcut creation:

```powershell
python ada_tool.py install studio --destination .build-tools/ada-tool/windows-x86_64/studio-yams-validation-install --no-shortcut --jobs 6
```

The run staged AdaMCP at `f6ebe0e9929f6134a585a354fac8b349dce6f043`, compiled
and linked `AdaEditor.exe`, packaged the distribution, and exited with code 0.
The installed distribution passed the CLI's Windows layout validation.

## Regression evidence

The original code failed the focused installer test on the stale cached path.
Green and Refactor passed with the same test. It also covers keeping a nonempty
shell override. The contribution runner checks the scoped diff, content,
secrets, Python lint and analysis, and the CLI suite.
