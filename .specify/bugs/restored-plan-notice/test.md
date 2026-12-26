# Verify reopened project notices

- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

The active conversation in the affected workspace contained an undismissed run error saved before the server restart. A regression test produces a new error through the local agent streaming path, verifies its notice, and reopens the saved snapshot in another editor. The saved event survives and the notice disappears. A later successful turn still dismisses the original notice.

An additional regression exercises a legacy run error with no event ID and verifies that A2UI feedback remains visible. Both cases were run through the contributor's Red, Green and Refactor checks. The provider in these tests uses local fixtures.
