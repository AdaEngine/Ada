# Compare environment assignments without repeating type erasure

- **Slug**: environment-subscription-copies
- **Fixed**: 2026-12-26
- **Assessment**: [Reproduction and diagnosis](assessment.md)
- **Status**: applied

## Behavior

[EnvironmentValues.swift](../../../Sources/AdaUtils/Environment/EnvironmentValues.swift) now keeps the assignment token and fingerprint with the stored payload. A subscription, a merge and a whole-environment comparison all recognize the same assignment. A new opaque assignment has a new token. A fresh value with the same fingerprint still requires equality. A non-hashable class uses identity, including through an optional. If a custom key erases its concrete type, the fallback preserves the original numeric bridging behavior. Reassigning an equal value still updates what a subsequent read returns.

Ordinary Hashable payloads retain the type information needed for comparisons. The conditional conformance tests Hashable on a value already constrained to Sendable. No cached AnyHashable crosses an actor boundary.

## Cost and lifetime

An immutable last entry identifies the snapshot. It is not stored in the underlying map. Replacing the same key, such as a child's view proxy, keeps the map shared. Replacing a different key moves the previous entry into the map. Every write installs a new last entry and each merge preserves the assignment tokens of its source. Two destinations that consume the same source cannot accidentally share a snapshot of different inherited values. There is no chain of older environments or process-wide value cache.

## Verification

See the [regression and measurement notes](test.md) for collision, ordering, merging, inheritance and view invalidation checks.