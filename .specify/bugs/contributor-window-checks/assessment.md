# Bug assessment — required checks for window integration

- **Source**: Contributor validation on main and Ada #259
- **Verdict**: valid
- **Result**: in-contract

The contributor profile requires a runtime recipe for window changes and
an advisory check for changed Swift manifests. The workflow supplies
neither for #259. Running the profile planner with the changed paths from
main commit d25a95a24 also reports two missing recipes. Both are required
even if all tests in the package have passed.

Use the existing macOS window and input tests for Mado changes and the
existing Window Play channel tests for Window Play changes. Supply a
GitHub advisory review for dependency changes. Keep the existing iPad,
GPU, OS jobs and aggregate required gate.
