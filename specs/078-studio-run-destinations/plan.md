# Implementation Plan — Run Destination across Studio

The approved [specification](spec.md) defines the launch choices and behavior. The [proposal](run-destination-proposal.png) defines the visible states. This work uses Swift 6.2 and AdaUI for the native and legacy Web packages, React for the main Web shell, and the existing localization and runtime services.

## Native workbench

- Reuse the Mac device picker shell across native workbenches. Feed it existing Apple and Android records and the available local, Web and AdaPlayer choices. Keep Apple tool discovery and Apple setup actions behind the existing distribution and project guards.
- Project the host's available destinations separately from the durable platform enum. Use the existing host-local Apple state and live Android IDs. Do not select an arbitrary Android target when a previous selection disappears. Revalidate through the Android tool resolver at launch.
- Refresh the eligible providers on open and on command. Use the existing task cancellation plus identity checks. Guard changes and Play through the production commands as well as picker rows. Preserve build-target and project selection persistence.
- Route full iPad local Play into the embedded runtime with the native workspace's lifecycle and Stop. Use the mobile workspace's current preview preparation with a touch-friendly picker there. Preserve the visionOS launcher and AdaPlayer.
- Use the existing themed search and button controls with provider-specific state, localized labels and focus behavior.

## Web shells

- In React, expose the browser choice near Run using the existing menu/dialog patterns; run and stop continue through the Studio controller.
- In legacy Web, expose the browser choice near Run with AdaUI and preserve its preview controller.

## Tests and verification

- Mount the native picker with a local selection, an emulator, and an authorized device. Verify direct endpoint selection, distinct rows, unavailable and busy behavior, and the local option while discovery fails. Exercise destination selection and persistence in existing project tests.
- Run a focused React interaction test through the mounted selector. Run the Web build, tests and localization checks. Run the native localization checker and focused Swift suites.
- Run the example through the normal hosted or staged applications per SC-001 to SC-004. Exercise actual Android and Apple tools and capture selected, open, unavailable and busy states with normal and narrow layouts. Record unavailable host/device evidence as blocked.
- Update the four existing guides named in the spec and regenerate the offline catalog. Use the existing DocC navigation and verify guide and catalog checks. The Windows emulator and mobile/browser local preview are the worked examples.
- Check scoped results through Spec Kit and the Ada contributor runner. Request independent review of the final code and evidence.

## Runtime contract

A row can be a runnable choice, a known unavailable choice, or a Build-only choice. The toolbar's label follows the visible selection. A local-capable host stays usable when discovery fails. A running session retains its destination until it ends.
