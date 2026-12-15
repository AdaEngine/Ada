# Collaborative Editing Validation Walkthrough

1. Open a portable AdaScript project in desktop Studio and authenticate two accounts against a local relay with editor sessions enabled. Join with the second account in Playground, admit it and open the same AdaScript file in both clients.
2. Type simultaneously in two lines and at one insertion point. Verify immediate typing, remote carets and convergence. Undo from one participant and check the other's contribution. Repeat with emoji and composition input.
3. Have one participant's agent edit that file, and have the other participant request a competing agent write. Observe the file's read-only status, queue status and cancellation. Edit another file and verify it stays available. Complete or cancel the first agent, and compare the second agent's base to the latest shared file.
4. Force a delayed local edit to arrive during lease acquisition. On a disjoint range, check automatic replay. On an overlapping replacement, check the review view, change the shared line again, and verify that stale resolution does not commit.
5. On one scene, move an entity and rename it concurrently. Verify both, test an overlapping property, then Undo one participant's action. Test editing the scene while an agent holds its file lease.
6. Save and reopen the host project. Verify accepted changes and repeat with Playground hosting and desktop Studio joining. Exercise Windows, macOS, older viewer compatibility, eight peers, disconnect and expiration. Capture the normal, locked, queued, recovery, focus and narrow-layout states.

Run individual Swift tests with the isolated editor SwiftPM scratch path. Run `pnpm test`, `pnpm run build` and `pnpm run check:localization` in `Editor/WebUI`. Run the offline documentation generator and its `--check` mode, and use the Ada runner for Plan, Review and Done.
