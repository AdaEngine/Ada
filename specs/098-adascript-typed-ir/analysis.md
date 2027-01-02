# Analysis of the approved typed IR experiment

- **Result**: ready

| ID | Category | Severity | Evidence | Resolution |
| --- | --- | --- | --- | --- |
| A01 | Measurement | Covered | spec.md FR-06, FR-07 and outcomes 3–4, plan.md lines 34–43, T001 and T006 | Freeze old sources first, check process blocks and per-frame results, isolate the two typed generators. |
| A02 | Correctness | Covered | spec.md FR-02–FR-05 and outcomes 1–2, plan.md lines 7–13 and 36–38, T002–T005 | Include zero selection, names, errors and budget parity in the real native path. |
| A03 | Integration | Covered | spec.md FR-01, outcome 5 and documentation, plan.md lines 15–32 and 45–47, T004–T008 | Scope names all code, compatibility, docs and evidence owners. Explicit experimental targets keep the default intact. |
| A04 | Validation | Existing formatting issue | The plan content check flagged trailing whitespace on existing lines of `src/cli/gravity.c` and a future link in quickstart. | The quickstart now names its future path. Preserve the pristine CLI for T001, remove flagged trailing space in T003 and repeat the content check. |

Both requirements checklists address selection, constraints and evidence. The model and native build contract preserve ABI and lifetime ownership. All three stories have independent tests, documentation and an independent review handoff. No conflicting or unsupported requirement was found. TDD, platform evidence, performance results and review are still outstanding.
