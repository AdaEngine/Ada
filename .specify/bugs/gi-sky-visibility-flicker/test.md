# Sky visibility flicker verification

- **Result**: verified

On Windows with SAGA Vulkan and an RTX 4070, the unchanged corner assertion failed before the fix at 2.4067% against a 1.5% limit. It passed at 0.4966% in Green and 0.5070% when rerun with the related GPU tests. The metric counts pixel differences of one displayed level or more between consecutive frames after settling. The fixture verifies that dynamic GI ran and that the crop contains a dark gradient.

Eight GPU tests passed. They cover the skylight corner, outdoor blotches, stationary sky visibility, roof opening and closing, a moving occluder, a fast camera turn, guided-ray stability, and CORTAO in a room with blocked sky. The roof test requires at least 90% of the settled change within six frames. The GIWalk Release build succeeded and its bundled resolve shader matches the tested source.
