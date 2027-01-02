# AdaUI exits when measuring a path

- **Slug**: path-bounds-crash
- **Created**: 2026-12-26
- **Source**: Measuring resized Studio row backgrounds in performance task 073
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Reproduction and expected behavior

Create a rounded rectangle from a resized row, inspect the path recorded by AdaUI and read its public `boundingRect`. On Windows the process terminates at `Sources/AdaUI/Path.swift` line 18 with “Unreachable code”. This was first observed in the local geometry diagnostic `runs-local/text-red2.log`. The accessor also terminates for an empty path and a simple rectangle. Accessing a geometry property on a valid public value must be safe.

## Cause and impact

The getter unconditionally calls `fatalError`. No editor event is needed to reproduce this. Inspection found no direct use of this getter by the running editor, so this finding does not explain the reported Animator stalls. It prevents safe geometry checks during this investigation and affects AdaUI callers that inspect paths.

## Remediation and verification

Compute the axis-aligned bounds of the stored line and Bézier segments, including interior extrema, in one traversal without tessellation. Keep the current point and subpath start consistent with `closeSubpath()`. Exercise empty paths, negative coordinates, multiple subpaths, rounded rectangles, ellipses, quadratic and cubic paths and degenerate segments. Verify a fresh query after mutation and preserve a copied path. Re-run the production getter in an isolated test process so a trap is reported as a failing test. No paint, input, asset format or GPU behavior changes are required.
