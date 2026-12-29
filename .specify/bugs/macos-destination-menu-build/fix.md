# Destination menu build repair

Removed the second `chrome` declaration from `EditorAppleDestinationMenu.body`. The remaining calculation reserves space for the six visible actions with Android support and three without it. It also accounts for the separate Android recovery action when shown.

The fix only removes the competing declaration. No additional runtime test is needed to reproduce a compiler redeclaration. The verification is the same macOS Release archive that exposed the failure.

Associate changes to this source with `EditorAppleDestinationTests` in the hosted contributor checks so the required runtime check has an existing owning suite.

Updated the three macOS process fixtures in `WindowPlayChannelTests` to instantiate the renamed `DesktopPlayProcess`. The assertions continue to cover pipes, exit status, and launch errors.
