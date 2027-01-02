# SwiftPM cannot resolve AdaEngine from a new Swift project

- **Slug** `swiftpm-release-dependency`
- **Created** 2026-12-30
- **Source** Release feedback in the supplied screenshot
- **Verdict** valid
- **Severity** high
- **Result**: in-contract

## Expected behavior

A newly created AdaScript + Swift project can resolve AdaEngine using its generated portable SwiftPM dependency. The user guide also documents adding AdaEngine by release version to an independent package.

## Reproduction

On Windows with Swift 6.3.1, run `swift package resolve` in a separate package whose executable depends on the `AdaEngine` product from `https://github.com/AdaEngine/Ada.git`. The test used the original release commit `93a6c0f81cee05310ab02166b344e1e5c4c21d11` from a local Git mirror. This exercises the SwiftPM source-control dependency path. The default generated `branch: "main"` form was also tested with the mirror branch pointing at that release commit.

| Consumer requirement | SwiftPM result |
| --- | --- |
| Release commit or `branch: "main"` | A revision-based package cannot depend on the local package `gravity-lang`. |
| Release commit with only the local Gravity declaration removed in a disposable copy | The same error occurs for `studiocore`. |
| `exact: "1.2.0"` | A stable-version package cannot depend on the unstable-version package `gravity-lang`. |

## Cause

The portable starter references AdaEngine by branch through `Editor/Sources/AdaPackageManifestTool/PackageManifestEditor.swift`. The release manifest declares `Sources/gravity-lang` and `Editor/StudioCore` as unconditional local packages in the default configuration. SwiftPM rejects the graph before compilation. GitHub `main` still has these two declarations at the time of this assessment.

## Remediation and regression coverage

Make both checked-in modules consumable through a source-control AdaEngine dependency. Keep the patched Gravity sources and the explicit developer and SDK overrides working. Test the actual hybrid-project manifest from outside the repository and check dependency resolution followed by a build. Include a release-version consumer test if semantic-version support is retained. The stable-version graph also contains revision pins, so resolving the branch alone cannot verify the documented version form. Make the fresh consumer check part of the release verification.

## Related feedback

The desktop bottom panel renders Problems and Build output through `EditorBottomPanel.outputLine`. The shared row uses plain `Text` without AdaUI's `.textSelection(.enabled)` modifier. Enabling selection is a separate Studio interaction improvement. Its acceptance should cover selecting and copying text, retaining diagnostic file navigation, and confirming behavior with long build output.
