# Project Dependencies convergence

**Status** Implementation verified on Windows. Contributor review remains open.

## Behavior and evidence

- SC-001 uses a real project fixture with an authored `Dependencies` folder, a direct library, a transitive library, and unused cached files. The regression test failed at the missing branch assertion on a previous native Studio build and passed on the updated workbench.
- SC-002 and SC-003 cover successful restore and remove, failed installation, invalid UTF-8, unavailable source files, a malformed lock at project startup, read-only Save and preview behavior, and active-file reveal. A separate filesystem smoke read `Health.ada` from the documentation example through the production dependency projection.
- SC-004 exercised pointer disclosure, source selection, English and Russian labels, visible keyboard focus, and Enter activation of Project Dependencies through the mounted Windows AdaUI navigator. SAGA Vulkan captured the [collapsed](evidence/collapsed-en.png) and [selected](evidence/selected-en.png) states at 282 px and the [narrow Russian](evidence/selected-ru.png) and [focused recovery](evidence/recovery-focused-ru.png) states at 224 px.
- The final Windows run passed 30 tests across the dependency tree, AdaScript libraries, project tree expansion, and Studio localization suites. The initial focused run identified the recovery row's keyboard focus issue. The updated accessibility attachment and recovery label layout passed the refactor and rendering checks. One earlier run missed the intermediate animation frame in the existing disclosure motion test. The complete rerun passed that test.
- Scoped strict SwiftLint, the localization script, the DocC guide check, and the 74-guide offline catalog check passed.

## Remaining contributor checks

The normal SwiftPM invocation reported a changing CLI source from concurrent work during compilation. The Windows tests linked the compiled Editor objects with the focused test product and recompiled the final sidebar object. The contributor runner rejects concurrent tracked and untracked changes outside this task, including `080-studio-cli-setup`, so the recorded TDD cycle and full Review and Done gates remain open. Independent review reran the source checks and examined the native test results and Vulkan recovery state. macOS and Linux rendering evidence remains unavailable.
