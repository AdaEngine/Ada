# Tasks for AdaScript authoring

- [x] T001 [US1] Add focused failing production-path tests and capture Red.
- [x] T002 [US3] Share schema extraction and verify ordered parity, error precedence and timing on both fixtures.
- [x] T003 [US2] Implement read-only draft analysis, baseline comparison, bounded concurrency and cancellation. Check imports, strictness, Unicode, duplicate IDs and repeated edits.
- [x] T004 [US1] Add desktop context and diagnostic tools, project snapshots, limits, stale checks, agent guidance and real project tests. Verify the 4 KiB fixture and dirty buffers.
- [x] T005 [US3] Ship reproducible measurements including all six products, VM and GC. Exercise the four damage cases and reject an incorrect checksum.
- [x] T006 [US1] Update both linked DocC articles, examples and navigation checks.
- [ ] T007 Run Green, Refactor, package and platform validation, DocC and convergence. Record SC-004 only with an authorized paired evaluation.
- [ ] T008 Obtain independent review and verify completion.

## Windows evidence, 2026-12-19

- The compiler suite passed 87 tests in an isolated Swift package. Red cases included a duplicate source and incomplete tokens. The final two desktop tests passed with a dirty buffer, a superseded request, cancellation, a changed disk file and project close. One new type error remained visible ahead of 125 pre-existing warnings.
- Three batches of 51 samples after five warmups each yielded 3,519 observations across 23 cases. The six schema products matched. All four damage cases passed in Gravity. Deliberately changing the expected result produced exit 12.
- MedievalArena median and p95 in milliseconds fell from 34.4023 and 38.4282 to 5.4377 and 9.3258. ThirdPerson fell from 12.2706 and 16.5334 to 1.9891 and 2.7832. These compare schema work only.
- On MedievalArena, serial lint took 2.9516 ms at median and four-worker lint took 1.8046 ms. For the arithmetic loop, temporary lists triggered 24 to 25 collections per invocation. Both scalar values and reuse had zero observed collections.
- In a separate Windows process, serial and parallel findings and metadata matched across 100 edits of an extra file in MedievalArena after ten warmups. Working set was 19,357,696 bytes after warmup, peaked at 20,525,056 and measured 19,824,640 after releasing the last result. Private usage rose from 4,616,192 to 5,332,992 bytes. These are process metrics. They cannot establish object lifetimes or exclude leaks.
- Offline documentation and focused article rendering were checked. Full DocC output with symbol graphs, the full contributor run and macOS verification remain outstanding. SC-004 remains unverified without an authorized paired model run. Keep T007 and T008 open.
