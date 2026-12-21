# Excess fragment work in Window Play

- **Result**: in-contract

At native 2048 × 1400 on M3 Pro the Valley siege uses a single geometry
encoder, but the main GPU command spans about 13.75 ms. Shading the sun
and the additional lights costs multiple milliseconds. The forward
fragment function still contains shadow modes the actual view does not
use. Check specialized code against the full shader on identical inputs.
Preserve resolution, attachment writes, material masks, all active lights,
filter footprint, debug modes and fallback behavior. No public setting
or change to authored scenes is needed.
