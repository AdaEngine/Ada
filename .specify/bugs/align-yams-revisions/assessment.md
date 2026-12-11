# Studio dependency resolution selects conflicting Yams revisions

- **Result**: in-contract

On the release branch, SwiftPM cannot resolve Studio when an adjacent AdaMCP checkout requests Yams at `fb676da`. The engine, Studio, StudioCore and the pinned AdaMCP already request `3709e2865e029167c701fc5a8189560a0d855ddf`. An ambient sibling checkout overrides the pinned AdaMCP even without an explicit request.

Use the pinned AdaMCP by default and retain the explicit local override. Honor the existing local Yams override in the Studio manifest, as in the other packages. Document the default and verify real SwiftPM resolution with the stale sibling still present.
