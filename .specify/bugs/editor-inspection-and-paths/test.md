# Editor component inspection and project paths verification

- Tested: 2026-12-11
- Result: partial

AdaMCP passed all 51 tests across 10 suites with the existing opt-in performance case skipped. The tested commit is a parent of the merge commit for AdaMCP PR 3.

The first focused Editor run passed 40 tests across seven suites, including component inspection and the project path regressions. The second focused run passed the Studio plugin and reworked layout regressions, with two assertion failures in the Inspector drag fixture. Full Editor validation remains open. Its first rerun after the component and CLI-path fixes completed 1,993 tests across 356 suites without a process crash and reported 52 issues.

The four Windows staging tests passed. Staging the pinned AdaMCP checkout also preserved the upstream component-inspection file byte for byte while applying the other Windows compatibility steps. Native Windows execution was not performed on this host.
