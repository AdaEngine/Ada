# OpenXR spatial panel integration

Register AdaUI after render setup. Give OpenXRHost a default empty SpatialView and one SpatialSession. Publish camera draws while routing immersive input. Use the tracking head once for both eyes. Keep the revision filter during right-eye extraction. Start after setup and stop before removing the renderer.

Map independent sides to controller rays and fingertip contacts in AdaOpenXR. Preserve the final tracked pose for release. Cancel invalid sources and gate rearming. Route panel candidates through SpatialSession before offering unconsumed gameplay grips to SpatialInteractionSystem.

Verify Windows and Android separately from synthetic input. Run Swift Testing, native frame checks, exporter tests and serialized GPU validation. Extend OpenXRVR, verify navigation and build the documented example.
