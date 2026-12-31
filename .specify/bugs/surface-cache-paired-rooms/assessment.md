# The paired panel check compares different radiance samples

- **Result**: in-contract

The Windows Vulkan check lightOnlyPanelOnAWallGathersNoBounce compares the surface cache in two identical rooms except for a panel. It sometimes fails the 70 percent check on the wall beside it. In isolated runs the same bare wall ranged from 0.00998 to 0.01271 at a fixed patch. The panel test in the full GPU run compared 0.00791 to 0.01252. A separate reproduction compared the same 0.00791 to 0.01223.

The distance fields complete in background jobs while the radiance shader samples different directions on each frame. Control field arrival for this one pair using the real field builder and its existing immediate scheduling option. Verify stable rendered measurements over separate runs. Preserve both scenes, sample points, frame counts, and all brightness and contrast requirements. Production scheduling and the other GPU cases stay asynchronous.
