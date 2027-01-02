# Repeated preparation of identical skinned parts

- **Result**: in-contract

The main and shadow passes already batch multiple skins sharing the same uniform page.
Preparing a thousand separate animated instances of one primitive repeats identical material and
part resolution in every cascade. In two consecutive release traces on Windows Vulkan, preparing
three cascades took 1.73 and 1.74 ms per frame. A trial reusing only invariant descriptors in
the same pass took 0.94 and 0.96 ms. Upload and bounds preparation also build transient data
per mesh. The wall time remained constrained by another stage.

Keep independent current/previous matrices, offsets, visibility, transforms, material identity,
winding and motion history. Avoid new public settings and changes in image quality, animation
frequency or shadow coverage. Verify part resolution work and the resulting instance data using
the existing visibility suite and skinned camera/shadow image tests.
