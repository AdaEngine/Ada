# macOS release installer signature verification fix

Pass the existing requirement to `codesign -R` as inline source by prefixing it with `=`. The Apple signing anchor, expected Studio bundle identifier, Team ID, notarization requirement, deep signature check and Gatekeeper assessment still apply.

The macOS regression test expands an actual notarized Studio archive using the installer extraction path and verifies it with the production signature checks. Supply an architecture-compatible archive through `ADA_STUDIO_TEST_MACOS_ARCHIVE`.
