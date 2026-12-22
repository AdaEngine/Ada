# Editor tests assume outdated fixture conditions

- **Result**: in-contract

The hierarchy menu test hard-codes English labels and uses them to select actions, so the real menu interaction fails under Russian preferences. The empty hierarchy assertion sits before the two chrome rows whose heights total 80 points. The project sidebar test conflates target-root filtering with expansion caused by opening a scene. The save achievement test reads an asynchronous award before its evaluation task completes.

Assert the localized labels, the geometry after both existing chrome rows, top-level target filtering independently of expanded rows, and await the expected saved-scene award. Keep the operating behavior of the Editor intact.
