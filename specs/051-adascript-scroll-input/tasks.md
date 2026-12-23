# Scroll input tasks

- [x] T001 Exercise both call forms, accumulation, four filter pairs, bad events, UI, repeat reads, frame reset and action compatibility with real input frames. Record behavioral Red.
- [x] T002 Implement the shared frame query and modal handling in AdaInput.
- [x] T003 Expose Vector2 in the compiler catalog and both script hosts. Exercise the script example and native host, record Green and Refactor.
- [x] T004 Refresh AdaScriptECS.md, verify its AdaScripting.md topic, example and offline catalog.
- [x] T005 Run contributor checks, compare behavior with the spec and prepare evidence for independent review.

## Validation and review

The same AdaScript test suite failed on the original engine and passed on
the implementation and refactor. The focused run covered 401 tests in 86
suites, including AdaInput, AdaScripting, macOS window routing and AdaUI.
The offline generator verified 71 guides. The independent review and
platform results are tracked separately in the contributor report and PR.

## Review follow-up

- [x] T006 Exercise a modal overlay sharing an input frame with a second window. Restrict its scroll capture to the window it serves, including single-surface routing. Repeat checks and independent review.
