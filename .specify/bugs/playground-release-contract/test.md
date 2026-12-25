# Release contract verification

- On the merged baseline, the native snapshot check rejected stale source fingerprints and WebUI reported 26 related failures. The Ubuntu signed-worker job rejected the duplicate SwiftTerm pin.
- The regenerated snapshot was exported by the Windows Ada Studio executable from the merged sources with the duplicate pin removed. The exporter verified 18 component schemas, 147 input bindings and 33 AdaScript API types.
- The lockfile retains the same SwiftTerm revision and contains one entry for each dependency identity.
- The production WebUI build succeeded with the rebuilt Cloud panels. All 446 WebUI tests passed.
- The Windows Editor suite reproduced the layout regression at EditorWindowLayoutScopeTests.swift:52. The assertions for control reuse and the absolute frame passed. The existing test covers the change in the inherited environment between selections.
- The same layout-scope test passed after the fix on Windows in 6.09 seconds, with all assertions retained. The native contract verifier still passes.
- All 2,176 Windows Editor tests passed after the fix. Contributor CI runs the existing layout-scope suite and the Studio web export in Chromium for the relevant release paths.

Run `python Editor/scripts/export-web-agent-contract.py --check` and the WebUI build and tests on the candidate. Keep the platform and deployment results separate from the contract check.
