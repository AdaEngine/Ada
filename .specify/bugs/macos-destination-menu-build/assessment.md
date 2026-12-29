# macOS Studio destination menu build failure

- **Result**: in-contract
- **Verdict**: valid
- **Severity**: high

The Ada Studio 1.2.0 standalone archive from commit `cb15ecc56` fails while compiling AdaEditor on macOS with Xcode 26.6. Swift reports `invalid redeclaration of 'chrome'` in `EditorAppleDestinationMenu.body`.

Archive the `AdaEditor-Standalone` scheme in Release with `ARCHS=arm64` and the pinned AdaMCP dependency. The destination menu should compile with enough room for the pinned actions when the device list scrolls.

Commit `ba9b06bdd` declared two values for the same height. The menu shows three common actions and three additional actions when Android destinations are available. Android recovery adds one more row. Keep the existing calculation that matches those actions and remove the duplicate. Re-run the macOS standalone archive to verify the compiler regression.

The hosted contributor job requires a runtime recipe for this path. Register the existing Apple destination tests for changes to this menu.

The full macOS package build with tests exposed another compiler failure on the same baseline. Three Window Play tests still reference `MacPlayProcess`, which was renamed to `DesktopPlayProcess` in commit `cb15ecc56`. Update the references so the required contributor tests can compile.

The compiled Editor suite also reproduced four regressions in the release checkout.

- Mixer inputs run through miniaudio's pitch resampler even though buses do not change pitch. The resampler can return the previous sample after the last voice stops. The engine's mixer-cycle test also aborts during teardown when several child buses still point at an input being destroyed.
- Native Extensions is inserted into the runtime settings view regardless of the selected project page. It displaces later settings headers.
- The grouped catalog test treats the documented desktop MCP authoring commands as grouped Cloud calls. Their six direct bindings need the same explicit coverage as the movie tools.
- An AdaScript native export can invoke a raw Clang from PATH with no SDKROOT. Determine the macOS host SDK for the C steps if the caller has not provided one.

The macOS contributor runner terminated Editor declaration analysis at file 1,172 of 1,213 after the configured 3,600 seconds. The source-specific analyzer had completed without violations. The production context check needs sufficient time for the complete scan.
