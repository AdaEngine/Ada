# Safe bounds for AdaUI paths

- **Slug**: path-bounds-crash
- **Fixed**: 2026-12-26
- **Assessment**: [Reproduction and diagnosis](assessment.md)
- **Status**: applied

## Summary

Reading `Path.boundingRect` terminated the process even for a normal rounded rectangle. The accessor now walks the stored segments once, using constant extra storage. It includes segment endpoints and any interior extrema. A move without a segment contributes no area. A segment after `closeSubpath()` begins at the previous origin, as the method describes.

## Changes

- [Path.swift](../../../Sources/AdaUI/Path.swift) evaluates the two axes separately. A control point inside the bounds already accumulated cannot enlarge that axis of a quadratic. The same holds for two enclosed cubic control points. Other curves use the roots of the derivative in the open unit interval. The computation uses double precision before producing the usual Float rectangle.
- [PathBoundsTests.swift](../../../Tests/AdaUITests/PathBoundsTests.swift) covers the original crash, copied paths, multiple and closed subpaths, negative coordinates, quadratic and cubic extrema, empty paths, ellipses and degenerate segments.

## Compatibility

The accessor reads the current elements without changing the value or retaining a cache. Path construction, paint order, tessellation, clipping and layout are unchanged. This crash surfaced while inspecting Studio geometry. There is no evidence that the editor uses the accessor on the measured drag path.
