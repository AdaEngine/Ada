# Await the Web output callback before asserting the destination

- **Slug** — web-run-output-order
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

The toolbar test now waits for the existing workspace task to finish after the mock records the Web command. The URL opener runs on the main actor during that task. The command, destination and Play state assertions are unchanged. No product code changed for this issue.

## Validation

Run the toolbar Web destination test as part of the full editor suite. It received a nil URL twice in full Windows runs. All 25 isolated attempts and three runs of its suite passed before the change, so the intermittent pre-fix failure was documented separately from deterministic Red evidence.

See [test results](test.md) for reproduction. This fix does not change authoring, public API, scene formats or configuration.
