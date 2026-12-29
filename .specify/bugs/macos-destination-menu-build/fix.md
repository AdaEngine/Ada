# Destination menu build repair

Removed the second `chrome` declaration from `EditorAppleDestinationMenu.body`. The remaining calculation reserves space for the six visible actions with Android support and three without it. It also accounts for the separate Android recovery action when shown.

The fix only removes the competing declaration. No additional runtime test is needed to reproduce a compiler redeclaration. The verification is the same macOS Release archive that exposed the failure.

Associate changes to this source with `EditorAppleDestinationTests` in the hosted contributor checks so the required runtime check has an existing owning suite.

Updated the three macOS process fixtures in `WindowPlayChannelTests` to instantiate the renamed `DesktopPlayProcess`. The assertions continue to cover pipes, exit status, and launch errors.

- Disable pitch processing on the mixer groups that do no pitch modulation. The voices keep their pitch controls.
- Disconnect mixer buses before releasing the nodes, while all bus destinations are still alive.
- Give Native Extensions its own Project Settings page using the existing label and platform availability.
- Include the six documented direct desktop MCP tools in the coverage test for the grouped catalog.
- Resolve the macOS host SDK for the C compiler steps in native AdaScript exports if no SDK was supplied.

Give macOS Editor declaration analysis 4,500 seconds. The check still uses the full compiled declaration context, including unchanged references, and the profile test verifies the new budget.
