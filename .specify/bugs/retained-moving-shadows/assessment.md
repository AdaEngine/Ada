# Cached shadow counts survive removal of the last moving caster

- **Result**: in-contract

A cached shadow tile prepares static and moving lists separately. When its last moving caster leaves, the early return skips preparation but the caller still merges both lists into visibility statistics. The previous draw items and their buffers can remain alive. Keep the static list intact, discard only the obsolete moving pass, and verify both its contents and counts on the first frame after removal in a native rendered scene.
