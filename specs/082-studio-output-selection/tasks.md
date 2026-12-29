# Tasks — Select and Copy Studio Diagnostics

- [x] T001 Extend `Editor/Tests/AdaEditorTests/EditorWorkbenchPanelTests.swift` to exercise panel selection and copying, including an empty panel and offscreen rows.
- [x] T002 Enable read-only selection in `Editor/Sources/AdaEditor/UI/Editor/EditorBottomPanel.swift` for Problems and Build Output, and implement both Copy All controls there.
- [x] T003 Add the English and Russian accessibility labels in `Editor/Sources/AdaEditor/Assets/Localization/en.json` and `Editor/Sources/AdaEditor/Assets/Localization/ru.json`.
- [x] T004 Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md` and regenerate the applicable offline guide entry.
- [ ] T005 Verify the full interaction in desktop Studio and compare the results with `preview.html`.
- [x] T006 Route the Studio Edit menu through `Sources/AdaUI/CoreUI/UITextEditingCommand.swift` and reuse selectable-text commands in `Sources/AdaUI/DSL/Nodes/TextViewNode.swift`.
- [x] T007 Forward Linux clipboard writes from `Sources/AdaUI/CoreUI/UIClipboard.swift` through `Sources/AdaUI/CoreUI/UIWindowManager.swift` to `Sources/AdaPlatform/Linux/LinuxMadoWindowManager.swift`.
- [x] T008 Measure the mounted rows of a horizontally scrolled `LazyVStack` in `Sources/AdaUI/DSL/LazyVStack.swift` so diagnostic text can receive pointer input and long lines can scroll.

## Validation Evidence

The focused Windows integration test passed after recompiling the changed AdaUI layout object and linking it into the Studio test executable. It mounted both panels and exercised diagnostic focus, keyboard copy, Edit-menu copy, drag selection in Build Output, an empty Problems panel, and Copy All with 80 rows. The preliminary layout dump showed a one-pixel Problems content width before the intrinsic measurement fix. The Studio localization and offline documentation checks passed. The mounted test does not provide packaged-app visual evidence.
