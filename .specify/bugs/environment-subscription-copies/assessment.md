# Unrelated environment updates invalidate a copied subscription

- **Slug**: environment-subscription-copies
- **Created**: 2026-12-26
- **Source**: [#323](https://github.com/AdaEngine/Ada/issues/323) and reproduction during 073
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract

## Reproduction and impact

Give an AdaUI view an environment action, copy the environment and change an unrelated integer. Ask whether the action's key changed. `EnvironmentValues.hasChangedValues` reports a change although the action assignment was copied. Merge that same stored action into one destination twice. The second merge increments the version again. Both can invalidate subscribed storage on an otherwise unrelated edit. Reassigning an opaque value must still be a change.

## Diagnosis

`ViewNode.updateEnvironment` checks the keys each property captured. The environment compares unboxed values by attempting to dynamically cast both to `AnyHashable`, then using reflection for reference identity. This has no way to recognize a shared opaque assignment. It also repeats classification when two rebuilt environments carry independent assignments of equivalent values. A fingerprint alone cannot establish equality.

## Expected remediation and checks

Use assignment identity when available. Resolve the appropriate comparison when storing a value and compare on fingerprint collisions. Keep the concrete value readable, including a new, equal value of a different numeric type in a key whose type is erased. Test references, closures, equal and colliding values, missing keys, merging, and the ignored view proxy. Measure independent rebuilt environments on a mounted AdaUI tree, including the cost of updating the tree.