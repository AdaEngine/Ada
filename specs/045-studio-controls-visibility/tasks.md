# Tasks for Ada Studio control visibility

## User story 1 — Read complex trees

- [x] T001 Red for independent appearance preferences and persistence in `Editor/Tests/AdaEditorTests/EditorAppearanceSettingsTests.swift`. Implement the selector and model in `Editor/Sources/AdaEditor/UI/Editor/EditorAppearanceSettings.swift`.
- [x] T002 Apply density and icon roles in `EditorProjectSidebar.swift`, `EditorProjectTreeRows.swift`, `EditorProjectFileAppearance.swift`, `EditorSceneHierarchySidebar.swift`, and `EditorChrome.swift` under `Editor/Sources/AdaEditor/UI/Editor/`. Cover effective row geometry, keyboard selection and stable identity.

## User story 2 — Reach workspace and Cloud actions

- [x] T003 Cover project switcher, avatar/sign-in, Editor/Agent button and menu actions with existing toolbar and menu tests. Implement in `EditorTopToolbar.swift`, `EditorToolbarRegions.swift`, `EditorAgentWorkspace.swift`, `EditorView.swift`, and `EditorToolbarLayout.swift` under `Editor/Sources/AdaEditor/UI/Editor/`; wire `Editor/Sources/AdaEditor/EditorMenuBar.swift` and the existing file/project command path.

## User story 3 — Learn and use command bindings

- [x] T004 Add Red/Green context-menu metadata and modifier matching tests in `Tests/AdaUITests/MenuBarModifierTests.swift`, `Tests/AdaUITests/KeyboardShortcutTests.swift`, and `Tests/AdaEngineTests/ContextMenuLayoutTests.swift`. Route Studio styles and keyboard display through `Sources/AdaUI/CoreUI/UIMenuBuilder.swift`, `Sources/AdaUI/DSL/Modifiers/MenuBarModifier.swift`, `Sources/AdaUI/DSL/Modifiers/ContextMenuModifier.swift`, `Sources/AdaUI/DSL/Modifiers/KeyboardShortcutModifier.swift`, and `Sources/AdaEngine/Scenes/ContextMenuPlugin.swift`.
- [x] T005 Audit toolbar, tree and viewport commands, surface genuine key assignments and focused routes, and use the shared tooltip visuals in `EditorSceneToolbarButton.swift`, `EditorTopToolbar.swift`, `EditorChrome.swift`, `EditorSceneViewportControls.swift`, `EditorPreviewPanelsLayout.swift`, and the owning context/menu code.

## Delivery

- [x] T006 Update English/Russian localization, durable designs and DocC guides, then validate offline artifacts.
- [ ] T007 Run focused and owning validations, compare the rendered native editor against the approved proposal, document constraints and check convergence.
- [ ] T008 Obtain independent Ada review, address findings, and verify completion evidence.



## Windows verification

The Release distribution was installed alongside the running preview. The final
window exercised the project picker at 1027 logical pixels and switched between
Editor and Agent with Ctrl+Shift+E. The ViewBuilder walkthrough verified the
signed-in avatar, Share Session from the avatar and via Ctrl+Alt+J, Shift+F10
on the project tree, F2 and Escape in the hierarchy, the independent tree-size
setting, and the interactive AdaScript preview. Both languages were rendered on
Windows. The 4K monitor used 150% scaling. The previous language and tree-size
preferences were restored.

Windows screenshots are available in the task's local validation folder.
The recorded Windows checks cover the targeted editor and context-menu suites,
strict SwiftLint, the localization catalog, and the offline guides. macOS, Linux,
Windows at 100% scaling, and signed-out browser authorization remain open
validation for T007. T008 awaits full platform evidence.
