# Implementation tasks — Ada Asset Store tab

- [x] T001 Capture the missing Project menu item and workbench tab lifecycle through focused Editor tests. Record Red before source changes.
- [x] T002 Route the menu and close command and implement tab lifecycle and retained browse state. Verify focused Green and Refactor results.
- [x] T003 Update the marketplace design and Editor Guide, regenerate the offline catalog, and validate both language catalogs.
- [ ] T004 Run the rendered quickstart and platform checks, record evidence, and resolve findings.
- [ ] T005 Converge against the approved spec and obtain independent review of the final change and evidence.

## Validation status

A staged Windows build showed the default tab strip, Project menu, open Store tab and return to the previous scene after closing by pointer or Ctrl+W. The final Windows build also closed all tabs with Ctrl+Alt+W and closed the test window with Ctrl+Shift+W. The four focused Store and menu tests passed. Evidence is under the Ada task's `windows-store-*.jpg` and `windows-store-tests-final.log`. The offline catalog verified 52 guides, and both language catalogs include the menu and close labels.

The wider Windows run reproduced the same split-resize and Movie Maker assertions in the pre-change binary. The full localization scan reports the existing Reach error label, and strict SwiftLint reports an existing menu test assertion. Native macOS, mounted Russian visuals, and the complete review gate remain pending.