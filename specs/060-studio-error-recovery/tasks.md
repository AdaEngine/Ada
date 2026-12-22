# Tasks: Project error recovery

## Phase 1 - Setup and baseline
- [x] T001 Register exact files and run production-path Red regression tests in Editor/Tests/AdaEditorTests/ProjectRecoveryTests.swift.

## Phase 2 - US1
- [x] T002 [US1] Select final step and bind operation lifetime in Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Commands.swift and EditorViewModel+Operations.swift. Cover success, cancellation and repeated attempts.
- [x] T003 [US1] Add verified, scoped cache and toolchain remedies to Editor/Sources/AdaEditor/Tooling/SwiftTooling.swift and local live actions in Notifications. Test stale windows and overlapping attempts.

## Phase 3 - US2
- [x] T004 [US2] Connect a safe, editable request in Editor/Sources/AdaEditor/UI/Editor/EditorViewModel+Recovery.swift. Test malicious output, draft preservation and fallback.
- [ ] T005 [US2] Render localized project cards in Editor/Sources/AdaEditor/UI/Editor/EditorNotificationPanel.swift and Assets/Localization. Validate log and copy, accessibility, English and Russian at 320 and 420 points in both chat layouts on Windows and macOS.

## Phase 4 - Validation
- [ ] T006 Run Green and refactor checks, including notification, workspace and agent regressions. Confirm actual result and platform evidence.
- [x] T007 Update Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNotifications.md, verify navigation, example and DocC.
- [ ] T008 Run converge, contribution validation, independent Ada review and completion checks.

## Verification notes (Windows, 2026-12-22)

- T005. Rendered English and Russian cards with SAGA Vulkan on Windows at 320 and 420 points. Checked retry, disabled, AI setup, cache, compiler and fallback cards. The log tap test opens all 510 lines. macOS, both chat layouts, display scaling and the complete keyboard and pointer matrix remain unverified.
- T006. Recorded two red, green and refactor cycles. The final linked Swift Testing runner passed 82 tests in 10 suites. Additional isolated Windows fixtures passed in English and Russian for a failed retry, cancellation, preserving a draft when creating the first session and reporting an independent import failure. Logs and renders are in the local contribution task directory. Cross-platform evidence remains open.
- T007. Built the AdaEngine DocC article using the Linux DocC toolchain and checked article navigation. Verified 70 offline guides.
- T008. Two independent reviews completed. Source findings were addressed. The full contribution report and remaining platform checks are outstanding.
