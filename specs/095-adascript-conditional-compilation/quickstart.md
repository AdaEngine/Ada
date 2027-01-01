# Verify conditional compilation in AdaScript

Use a checkout with the pinned Swift toolchain and a working Studio SDK. Run the following in the repository root. See [the language contract](contracts/conditions.md) and [the scenarios](spec.md#user-scenarios--testing).

```text
swift test --filter AdaScriptCondition
swift test --filter AdaScriptAvailability
swift test --package-path Editor --filter EditorAdaScriptCondition
python scripts/check-docc-guides.py
python Editor/scripts/update-offline-documentation.py --check
```

1. Call the first example from a startup system. Build the same project in Debug, Release and Debug. Inspect output and unpacked scripts for `spawn-debug-only`. Enable `DEMO` in one named target. An unset flag selects the fallback.
2. Build for Web and select a different local destination. Verify the correct branch and the lack of disabled declarations in the generated and packaged sources. Repeat with a restored library. Edit a directive to remove its terminator. Check its location and the last working Play generation.
3. Exercise the version examples from a Studio tool and in a game on the same host. Only the tool can observe a qualifying Studio. Check the iOS example on runtimes below and at the threshold. Compare VM and native player behavior where supported.
4. Use the annotated adapter from Story 4. With an older Studio, the guarded call can compile and the old path reports a migration warning. Removing the guard must cause a diagnostic at the new method. A dynamic invocation must fail before entering an unavailable body.

Record actual host and SDK versions. Controlled contexts exercise selection truth tables. Real packages, deployed runtimes and browser launches require separate evidence.
