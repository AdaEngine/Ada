# macOS release installer signature verification

- **Result**: in-contract
- **Verdict**: valid
- **Severity**: high

The public macOS installer selects and downloads the Apple Silicon hotfix ZIP from GitHub Release `v1.2.0` and then rejects the signed application. The same signature requirement fails with `invalid requirement specification` on the previous macOS build.

`verify` in `Editor/scripts/studio-install/validate.go` passes the requirement expression as the argument to `codesign -R`. The tool interprets that argument as a filename. Prefixing the expression with `=` tells `codesign` to parse the argument as requirement text. The existing Apple anchor, bundle identifier, Team ID and notarization requirement remain in force alongside deep signature verification and Gatekeeper assessment.

Exercise the production archive extraction and validation with the notarized Apple Silicon ZIP before and after the fix. Run the rebuilt universal installer against GitHub Release `v1.2.0` and confirm the installed bundle reports build `20261230`.
