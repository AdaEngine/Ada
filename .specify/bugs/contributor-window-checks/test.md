# Tests — required checks for window integration

- **Result**: verified

The runner plan for the changed paths from main commit d25a95a24 and the
local #259 checkout originally blocked on missing runtime and advisory
recipes. Evaluating the amended workflow step against those path sets
selected the Window Play and Mado runtime suites respectively, the iPad
recipe and the dependency graph comparison in both cases.

The dependency command successfully reviewed the added Mado package from
the published PR comparison. Synthetic graph pages verified that a
removed advisory does not block the review and that an added advisory,
absent advisory data, malformed records and persistent snapshot warnings
all fail the command. The checks also exercised a second page, a successful
snapshot retry and the first-parent comparison used by a manual run. The new
PR run is needed to validate GitHub-hosted execution for the new head.
