# Keep streamed replies local to their row

- **Slug** — streaming-transcript-invalidation
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Reconcile the latest goal ID in EditorAgentTranscriptState. The parent observes only that ID for the workflow cards. Streamed text updates a single row and leaves the ID untouched. Both standalone and model-backed transcripts use the same goal selection logic.

## Validation

Edit the fortieth formatted response. The test originally observed 625 node rebuilds and requires fewer than 100 while the history row and list remain unobserved. The existing workflow test checks that a new goal supersedes a pending one and leaves completed goals alone.

See [test results](test.md) for reproduction. This fix does not change authoring, public API, scene formats or configuration.
