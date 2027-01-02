# Keep a single sky probe from clipping stable history

- **Result**: in-contract

## Reproduction

The thin slats test intermittently exceeds its twenty-level limit on Vulkan. Over one hundred frames after warm-up, a fixed camera shows 67 pixels changing by more than 20 green levels on an RTX 4070. A single contributing probe has no spatial range, yet the sky channel clamps its history to that sample. Other channels already use a slower blend with the valid previous surface in this case.

## Constraints

Keep the depth and normal rejection, camera-cut logic, fallback sky, multi-probe range clamps, bounce resolution, light response and existing tolerance. Cover a longer sample sequence without retaining more frames. Verify adjacent surfaces, relighting, camera movement and the other screen probe tests.
