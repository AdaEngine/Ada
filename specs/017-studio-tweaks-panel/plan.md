# Implementation Plan: Studio Tweaks Panel

**Branch**: `017-studio-tweaks-panel` | **Date**: 2026-12-08 | **Spec**: [spec.md](spec.md)

## Summary

Add a project-owned `Tweaks/` folder of declarative control groups, a desktop **Tweaks** tool that resolves them against the open scene and writes single fields through the normal document history, and three tools on Studio's MCP server to manage the files; Ada AI writes the same files through its validated file tools. Decisions are recorded in [research.md](research.md), entities in [data-model.md](data-model.md), interfaces in [contracts/tweak-tools.md](contracts/tweak-tools.md).

## Technical Context

**Language/Version**: Swift 6.2 language mode; Swift 6.3.1 toolchain on Windows
**Primary Dependencies**: AdaUI, Yams, MCP (existing editor dependencies only)
**Storage**: `Tweaks/*.tweak` YAML files inside the opened project
**Testing**: Swift Testing in `Editor/Tests/AdaEditorTests`
**Target Platform**: AdaUI desktop editor (macOS, Windows, Linux)
**Project Type**: desktop editor feature, `Editor/` package only
**Performance Goals**: a drag over 100 lights is visible within 100 ms
**Constraints**: no engine changes; no change to A2UI; one Undo step per interaction
**Scale/Scope**: 64 groups, 32 controls per group, 1,000 targets per control

## Constitution Check

- Approved behavior: spec revision `30e3cd07` approved by the user on 2026-12-08.
- Engineering evidence: Red/Green/Refactor for model, resolution, writing, history and tool tests.
- Contributor and user experience: new guide, navigation, bundled skill; approved visual proposal; rendered verification.

No violations.

## Project Structure

```text
Editor/Sources/AdaEditor/Tweaks/
├── EditorTweakDocument.swift      # file model, parsing, validation, limits
├── EditorTweakStore.swift         # safe list/load/save/remove under Tweaks/
├── EditorTweakResolver.swift      # targets, current value, mixed and broken states
├── EditorTweakWriter.swift        # field writes, including colour and radiance
├── EditorTweaksViewModel.swift    # panel state, interactions, new-group badge
├── EditorViewModel+Tweaks.swift   # workbench, agent chat and selection integration
└── EditorTweakCheck.swift         # validation of a group against its scene, shared by tools and file writes
Editor/Sources/AdaEditor/UI/Editor/
├── EditorTweaksSidebar.swift      # panel and its empty, Play and error notices
├── EditorTweakGroupView.swift     # one group, its actions and states
├── EditorTweakControls.swift      # number, toggle, colour and choice rows
└── EditorTweakSlider.swift        # themed slider with drag end and arrow keys
Editor/Sources/AdaEditor/Agent/EditorAgentTweakTools.swift
Editor/Sources/AdaEditor/Assets/AgentSkills/ada-tweaks/SKILL.md
Editor/Documentation/Tweaks.md
Editor/Tests/AdaEditorTests/EditorTweakDocumentTests.swift
Editor/Tests/AdaEditorTests/EditorTweakApplyTests.swift
Editor/Tests/AdaEditorTests/EditorTweaksPanelTests.swift
Editor/Tests/AdaEditorTests/EditorAgentTweakToolsTests.swift
Editor/Tests/AdaEditorTests/EditorTweakGuideTests.swift
```

Existing files touched: the tool strip and right sidebar (`EditorView.swift`, `EditorRightToolStrip.swift`, `EditorChrome.swift`), workbench history (`EditorWorkbenchViewModel*.swift`, `EditorDocumentHistory.swift`), `EditorSceneLiveEdits.swift` (expose the in-place type set), `EditorViewModel.swift`, `EditorViewModel+StudioTools.swift` (selecting objects keeps Tweaks open), agent tool routing and file access (`EditorAgentMCPTools.swift`, `AdaEditorApp.swift`, `EditorCloudToolHost.swift`), localization JSON, offline documentation script and catalog, `EditorGuide.md`, `AgentGuides/agent-interface.md`.

## User documentation

Article `Editor/Documentation/Tweaks.md`; navigation from `Editor/Documentation/EditorGuide.md`; offline catalog through `Editor/scripts/update-offline-documentation.py`; the article's example file is loaded by a test.

## Complexity Tracking

None.
