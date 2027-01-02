# Implementation analysis

- **Result**: ready

| Approved requirement | Planned evidence |
| --- | --- |
| FIFO, two owned attachments and bounded reuse | T001–T003 cover lease ordering, capacity, completion and abandonment. |
| Resize, close, temporary acquisition failure and independent windows | T002–T004 cover stale generations, retirement and normal render-world acquisition. |
| Compare Ada wait, SAGA gate wait and displayed cadence | T005 retains the fixture and pinned-revision capture, with any unavailable timings reported explicitly. |
| User guidance and independent review | T006–T007 cover the DocC article, Studio's offline entry, convergence and review. |

The window path may retain a submitted old-generation attachment until its ticket retires. Unsubmitted frames from a previous size are dropped by design. The Ada-only comparison uses the original pinned revision. The integration uses the published SAGA cap and queue ordering from PR #23. The engine, Editor and Perihelion pins agree. Synthetic frame-start-to-display samples cannot establish real input-event latency.

## Native drawable follow-up

T008 covers the capacity change and distinguishes the Ada and native pools. T009 covers presentation progress and transitions while work is outstanding. T010 covers user guidance and the release boundary. Configuring the limit after SAGA attachment leaves restoration to the same SAGA surface that captured the original setting. Scope is limited to synchronized macOS windows and uses the existing pinned worker acquisition.
