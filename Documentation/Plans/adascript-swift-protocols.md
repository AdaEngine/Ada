# AdaScript Swift protocol implementation plan

Approved design: [Swift protocols implemented in AdaScript](../Designs/adascript-swift-protocols.md).

1. Define the plugin contract registry and the shared script metadata for
   `@implements` declarations. Exercise validation and plugin module boundaries.
2. Connect concrete Swift adapters to the scoped script invocation path in
   both VM and AOT. Verify method arguments, return values, error propagation,
   retirement of instances, and availability of plugin metadata in Studio.
3. Ship the concrete Noise2D integration. Verify octave frequency and output
   with the real FractalNoise and preserve the original diagnostic on NaN.
4. Add the user-facing DocC guide, configure its navigation, run examples,
   and obtain independent review.

## Implementation notes

The published examples read `Vector2` components by index, matching the existing list
representation in both AdaScript runtimes. The accepted example's `point.x` illustrates
reading the same component. The native bridge checks the compiled class, implementation
annotation, method names, and parameter names alongside the original source schema.
The native compiler lowers source types before emitting code.
