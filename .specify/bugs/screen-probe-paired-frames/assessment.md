# The paired ray-guidance measurement compares different sampling histories

- **Result**: in-contract

A full Windows Vulkan run failed FR-304 with guided change 0.007918 above the required 0.006317 upper bound. Repeated isolated runs of the unmodified test produced different first-frame images and several reversals of the ratio. Paired rooms settle after a variable number of frames when their mesh distance fields arrive asynchronously. This changes which samples contribute to the two histories.

Test the real geometry and shader in both rooms with the same deterministic field scheduling already used for the paired surface cache probe. Keep the 48-frame measurement, pixel sample, tuning flags and 1.5% improvement requirement. Preserve asynchronous behavior outside those paired fixtures. If equal initial conditions still fail the contract, investigate the renderer separately.
