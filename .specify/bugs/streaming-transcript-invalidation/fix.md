# Keep streamed replies local to their row

- **Slug** — streaming-transcript-invalidation
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Implementation

Keep workflow events in EditorAgentTranscriptState while reconciling the transcript. The parent observes this subset instead of reading the complete session. Unchanged workflow events do not trigger a write. Both standalone and model-backed transcripts use the existing goal selection logic.

## Validation

Edit the fortieth formatted response. The test originally observed 625 node rebuilds and requires fewer than 100 while the history row and list remain unobserved. The existing workflow test checks that a new goal supersedes a pending one and leaves completed goals alone.

See [test results](test.md) for reproduction. This fix does not change authoring, public API, scene formats or configuration.
