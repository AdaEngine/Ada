# Bug assessment — missing Swift build contexts in contributor validation

- **Source**: Local publication check for Ada #259
- **Verdict**: valid
- **Result**: in-contract

A clean native macOS build succeeds, but strict analysis reports missing
compiler commands for the Web export command plugin and the Linux platform
tests. Both targets exist on main and are excluded from the default macOS
package graph. The task requires their changed files to reach SwiftLint
with actual compiler arguments.

Select a contributor-only context when the paths include either target.
Include the command plugin target in the native graph for that check and
compile the guarded Linux test source with its X11 dependency conditional
on Linux. Preserve the native renderer, the real Linux runtime tests and
the existing strict analyzer coverage requirement.
