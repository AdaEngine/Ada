# Verification of AdaUI path bounds

- **Slug**: path-bounds-crash
- **Tested**: 2026-12-26
- **Assessment**: [Reproduction and diagnosis](assessment.md)
- **Fix**: [Changes](fix.md)
- **Result**: verified

## Summary

Run `swift test --filter PathBoundsTests` from the engine root. Run in a separate process when testing the original implementation, since a trap aborts the test executable. The expected rectangle for the first rounded background has origin (−20, 7) and size 174 × 23. The two interior extrema of the cubic have y-coordinates approximately ±3.464102. Cases also exercise a cubic whose derivative is linear and a quadratic that follows a closed contour.

## Evidence

Windows x64, Swift 6.3.1 Debug. The local verification command recompiles AdaUI and the checked-in suite using the isolated SwiftPM build arguments and launches Swift Testing as a child. The parent records its exit and output so a process trap cannot appear as a successful test.

| Phase | Local contribution run | Outcome |
| --- | --- | --- |
| Red | `tdd-1798307593343425600` | AdaUI trapped at Path.swift line 18 with “Unreachable code”. |
| Green | `tdd-1798307992331919500` | All four tests passed. |
| Refactor | `tdd-1798308091561751200` | A fresh compilation and another run passed all four cases. |
