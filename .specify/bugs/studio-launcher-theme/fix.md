# Studio launcher theme fix

- **Slug** studio-launcher-theme
- **Fixed** 2026-12-27
- **Assessment** [Launcher theme](assessment.md)
- **Status** applied

## Summary

The launcher now uses the Ada Studio workspace colors, header, tool strip,
search field and project type selector. It preserves project storage, the
three panels, the current logo, recently opened project actions, template
choices and editable sample downloads.

## Changes

| File in the editor | Change | Effect |
| --- | --- | --- |
| `UI/ProjectOpeningView.swift` | Updated | The tool strip, navigator and detail header use Studio sizing. The search and package action frame a scrolling list. |
| `UI/ProjectOpeningControls.swift` | Added | Shared launcher rows, commands and name fields use the editor palette. Keyboard focus, current choice, hover and disabled states are distinct. |
| `UI/ProjectOpeningCreation.swift` | Added | The form scrolls independently of its action footer. Version control uses single-surface choices with a check mark. Lore has one help action. |
| `UI/ProjectOpeningDetail.swift` | Added | Landing actions, links, error presentation and project details share the same type scale and spacing. |
| `UI/ProjectOpeningRecentProjectRow.swift` and `UI/ProjectOpeningRenameDialog.swift` | Updated | A missing project has an info icon and retains its context menu. Rename uses a labeled field and supports cancel and submit. |
| `UI/ProjectOpeningViewModel.swift` | Updated | Sample navigation uses a play icon. User-visible project feedback is localized. |
| `UI/EditorExamplesView.swift` | Updated | The visible selection determines the description and download target. Search preserves the previous choice. Loading, retry and download states use the same commands. |
| `Cloud/EditorAICreditsView.swift` and `UI/Editor/EditorEnumField.swift` | Updated | Account controls fit the header and the shared drop-down accounts for the touch idiom. |
| `Assets/Localization/en.json` and `ru.json` | Updated | Added launcher messages and translations. |
| [Studio Guide](../../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md) and `Assets/Documentation/catalog.json` | Updated | The guide describes the project chooser, search, templates and opening a sample. The embedded guide is regenerated from the article. |

## Tests added

- `ProjectOpeningThemeTests.swift` mounts the launcher, checks theme draw
  commands, header and search geometry, tooltip placement, keyboard activation,
  example filtering and tablet controls.
- `ProjectOpeningSnapshotTests.swift` exercises the AdaUI view with the SAGA
  renderer in an isolated test process. Set `ADA_LAUNCHER_SNAPSHOTS` to an
  output directory and set `ADA_SHADER_SNAPSHOT_LANGUAGE` to `en` or `ru`.
- `EditorExamplesUITests.swift` checks the immersive sample requirements and
  cancellation when leaving and returning to Samples. It and
  `ProjectLocationPickerTests.swift` compare localized messages.
- The existing contributor validation workflow runs all three non-rendering
  suites as its runtime check for changes to the launcher or sample catalog view.

## Local verification

The original view failed the new theme suite. The first corrected version
passed all seven tests. Additional checks caught a collapsed navigator list
and a header identifier that appeared before the form had opened. After the
layout fixes, Windows screenshots exposed the remaining long-label and field
alignment cases. Review also caught a missing visionOS notice and a cancelled
request that blocked catalog loading. The expanded run passed 106 tests.
See [verification](test.md) for the final results and host limitations.

## Deviations from assessment

None. The settings route, project system, catalog service, installed application,
game-authored UI and Studio theme definitions are unchanged.

## Follow-up

Compare native touch behavior and platform window insets on Apple hosts.
