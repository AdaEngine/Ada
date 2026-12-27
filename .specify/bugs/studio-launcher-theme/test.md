# Studio launcher verification

- **Slug** studio-launcher-theme
- **Tested** 2026-12-27
- **Assessment** [Launcher theme](assessment.md)
- **Fix** [Native Studio controls](fix.md)
- **Result** Verified on Windows

## Summary

The launcher now matches the workspace tool strip, navigator, fields and
commands at the default window size. The project form keeps its actions in
view. Templates, loading, search results and errors use the same panel layout.
The original clipped tooltip and overlapping Lore content did not recur.

## Windows captures

These 1024 × 700 frames use the test project list and sample catalog.
The project form shows keyboard focus with Lore selected.

| [New project in Russian](new-project-ru.png) | [Templates](templates-en.png) | [Samples](samples-en.png) |
| --- | --- | --- |
| ![New project with the name field focused](new-project-ru.png) | ![Available templates and project commands](templates-en.png) | ![Selected sample and download commands](samples-en.png) |

## Checks performed

| Check | Command or action | Result | Observations |
| --- | --- | --- | --- |
| Original failure | Run `ProjectOpeningThemeTests` against the previous launcher. | Reproduced | Seven tests reported 30 issues, including an 80 point sidebar where the workspace uses 32. |
| Layout and interaction | Run `swift test --package-path Editor --no-parallel --filter ProjectOpeningThemeTests`. | Passed | Seven tests cover surfaces, dimensions, the tooltip, the project type selector, filtering and touch targets. |
| Catalog and location regressions | Run the theme suite together with `EditorExamplesUITests` and `ProjectLocationPickerTests`. | Passed | The new tests reproduced four failures before the fix. All 12 tests passed after restoring the visionOS requirements, handling cancellation and checking localized messages. |
| Related regressions | Run the launcher, location picker, project store and packaging, examples, credits, enum menu, localization, Lore and sidebar hover suites. | Passed | 106 tests across 17 suites in the Windows development build. |
| Windows window | Use the section buttons, search recent projects and samples, clear a filter, open and dismiss the project type menu and open the project context menu. | Passed | The tooltip is visible outside the strip. Focus, the white caret and the restored selection remain visible. |
| Rendered states | Run the snapshot test separately for English and Russian. | Passed | 19 images per language using SAGA Vulkan, including pointer feedback, focus, validation, metadata, long paths, visionOS requirements, download progress, no results and service errors. |
| Source and guides | Run SwiftLint on the changed Swift files, `python script/check_studio_localization.py`, `python scripts/check-docc-guides.py` and `python Editor/scripts/update-offline-documentation.py --check`. | Passed | Both catalogs and the embedded guide match their sources. |

## Reproduce the rendered checks

Run the following commands in PowerShell from the repository root with the
native Studio dependencies configured. Each locale uses a fresh test process.

```powershell
$previousLocale = $env:ADA_SHADER_SNAPSHOT_LANGUAGE
$previousDirectory = $env:ADA_LAUNCHER_SNAPSHOTS
try {
    foreach ($language in @("en", "ru")) {
        $env:ADA_SHADER_SNAPSHOT_LANGUAGE = $language
        $env:ADA_LAUNCHER_SNAPSHOTS = Join-Path $PWD ".build-tools/launcher/$language"
        swift test --package-path Editor --no-parallel --filter ProjectOpeningSnapshotTests
        if ($LASTEXITCODE) { throw "Launcher snapshot test failed for $language" }
    }
} finally {
    $env:ADA_SHADER_SNAPSHOT_LANGUAGE = $previousLocale
    $env:ADA_LAUNCHER_SNAPSHOTS = $previousDirectory
}
```

Compare `projects.png`, `hover.png` and `pressed.png` for pointer feedback.
Inspect `focused.png` and `validation.png` for the project name field and
`templates.png`, `loading.png`, `examples.png` and `immersive.png` for the other sections.
The test records picker requests and external destinations locally.

## Output excerpts

```text
(sidebar.absoluteFrame.width → 80.0) == (metrics.toolStripWidth → 32.0)
Test run with 7 tests in 1 suite passed after 2.442 seconds.
Test run with 12 tests in 3 suites passed after 0.873 seconds.
Test run with 106 tests in 17 suites passed after 15.932 seconds.
```

## Residual risks

Windows renders the shared tablet layout with simulated safe areas.
Physical touch, native iPadOS, macOS and Linux windows remain unverified.
The tests do not require a live account or depend on external sites.

## Recommendation

The reported visual issue is resolved on Windows. Check native insets and
touch interaction on an iPad when a device is available.
