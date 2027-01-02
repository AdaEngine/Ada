# Tasks — Ada Studio CLI Setup

## User Story 1 — Set up the missing command

- [x] T001 [US1] Resolve CLI availability and route the session notification to current-user installation or the official guide.
- [x] T002 [US1] Verify path discovery, missing-launcher recovery and session deduplication.

## User Story 2 — Use an existing CLI executable

- [x] T003 [US2] Add the global CLI settings page, file selection, persistence, validation and the explicit version check.
- [x] T004 [US2] Test settings navigation, path persistence, invalid-path recovery and version checking.

## Delivery

- [x] T005 Localize the two surfaces and update the CLI guide, navigation, offline catalog and contributor reference.
- [ ] T006 Run the applicable contributor, native, and documentation checks. Converge and obtain independent review.

## Verification Status

The focused Windows package run passed 19 tests. The packaged Windows Studio opened, and standalone Windows and Ubuntu CLI checks verified discovery and version reporting. Ubuntu also exercised installation and failure recovery with temporary shell profiles. Localization and documentation checks passed. Independent source review found no remaining code defects. Native macOS runs, desktop interaction screenshots of the changed controls, and formal contributor closure are pending. The initial TDD run stopped at environment setup, and the contributor gate currently reports concurrent changes outside this work item.
