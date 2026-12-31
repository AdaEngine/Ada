# Ada Mirror Apple platform implementation plan

## Summary

Add standalone tvOS 18 and visionOS 26 development app schemes. Share the existing receiver, portable artifact and windowed runtime. Connect native tvOS focus and Game Controller routing to the Siri Remote, and use the engine's Compositor Services renderer for headset playback.

## Ownership and technical context

- Editor XcodeGen owns the platform wrappers, icon assets, Bonjour and controller declarations. Keep the existing desktop, iOS and Studio VR launch roles. VisionOS selects a companion scene set before creating a Studio workspace. tvOS starts a native focus host whose root owns controller routing.
- Editor Player owns the shared pairing, snapshot lifetime, local presentation and logs. Apply receiver-platform validation after decoding the same snapshot used by existing peers. PlayerConnect keeps its existing wire messages. Local Stop returns the existing stopped status to the current pair.
- AdaInput owns remote profile mapping. Route modern directional-pad/center inputs and equivalent micro-gamepad controls through existing gamepad events. Let the TV host switch between native focus and gameplay capture. Neutralize held input when ownership changes.
- Reuse the portable runtime configuration during immersion and the existing spatial renderer for stereo and input. Serialize immersive world replacement, retire canceled work, and track which presentation owns the current deployment. Keep the current window usable for errors and local exit.

## Constitution check

The user approved revision `b2a6028d95fc52cd19b2fa5d3015dc593aeda211bf5686037e58da15e9e49cfb`. Match the approved visual proposal. Preserve unrelated work and keep the task scope explicit. Validate transport with real loopback, and report builds, simulator runs, physical devices and LAN tests separately.

## Project and documentation

Update `PlayerPreview.md` and `VisionOSImmersive.md` in the AdaEngine DocC catalog, retain Topics and offline discoverability, and verify the examples, DocC links, offline catalog and localization. Provide steps for using Siri Remote input actions and a 3D startup scene with a spatial control on visionOS.

## Validation

Start with a failing receiver behavior test for local Stop and its Studio status. Cover companion lifecycle, input ownership and presentation changes where observable through production code. Run Swift Testing for PlayerConnect, the relevant Editor and AdaInput suites, generated scheme checks, target builds, rendered simulator checks, and physical-device tests when devices are available. Run documentation and localization checks, Spec Kit convergence, Ada review preflight and independent review.
