# Verification and efficiency evidence

## Matched Review fixture

The Windows fixture uses the same prepared repository, work item and runtime recipe with three runs in each scenario and version. The build fixture pauses for 850 ms and the WebUI test fixture pauses for 750 ms. Timing includes CLI startup. A missing runtime recipe triggers the blocked case. The ready case executes all original commands and verifies the WebUI file-and-command fixture.

| Measurement | Before | After |
| --- | ---: | ---: |
| Median time to the known blocker | 3.009 s | 0.751 s |
| Blocked runs that started the build | 3/3 | 0/3 |
| Ready run median elapsed time | 4.287 s | 4.467 s |
| Ready check statuses | 7 passed, 1 not applicable | 7 passed, 1 not applicable |

The known blocker appeared 2.258 seconds sooner (75.1%). The ready batches ran every check with the same outcome. These are elapsed times on the controlled fixture.

Of the 76 saved reports in the audit baseline, 13 include a prerequisite already known to be missing. Those runs reached the first such blocker after a median of 22.1 minutes of recorded check time. This is the historical opportunity for early detection.

## Instruction and diagnostic context

Token counts use `tiktoken 0.12.0` and `o200k_base`. Guide text uses normalized line endings. The same saved raw logs are used for both columns. The baseline uses the last 40 raw lines. The new column includes the full JSON preview, metadata and line terminator.

| Sample | Before, estimated tokens | After, estimated tokens | Preview bytes |
| --- | ---: | ---: | ---: |
| Root `AGENTS.md` | 5,581 | 1,080 | — |
| Long successful build | 180,156 | 353 | 1,555 |
| Failed build | 477 | 80 | 340 |
| Failed Swift test suite | 339 | 615 | 2,697 |

The root guide saves 4,501 tokens (80.6%). The failed Swift test preview contains eight actual failure diagnostics. Its short raw tail was smaller and contained mostly passing tests and the final failure count. Every measured preview stays below the 4 KiB limit. These measurements describe the inputs and tool outputs, with no estimate of subscription quota consumption.

## Regression coverage

- The new contributor runner tests demonstrate Red → Green → Refactor on the registered CLI cases. Coverage includes unchanged ready-profile commands, no check execution or report replacement for known blockers, workspace paths prepared by earlier checks, Windows lookup outside PATHEXT, unchanged quick and stateless behavior, UTF-8 limits, Swift Testing failure priority, diagnostics after long whitespace, and unchanged or unavailable retained evidence.
- The documented runtime-log test command passed both tests. The standalone preflight and diagnostics examples were exercised through the production CLI in the controlled fixture and against the saved audit reports.
- Review and independent approval cover the final tooling scope. The benchmark exercises a controlled CLI workspace and the log preview reads authentic retained Windows logs. Engine and Studio runtime builds are outside this tooling profile.
