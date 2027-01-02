# Ada Mirror Apple platform tasks

## Shared receiver and application setup

- [x] T001 Record behavioral Red, Green and Refactor for cancellation during Stop, and verify local Stop using a real paired PlayerConnect session.
- [x] T002 Add standalone app targets and platform launch roles, retaining shared snapshot installation, actual-platform validation, pairing and logs. Covers FR-001 through FR-003.

## Apple TV

- [x] T003 Wire directional and micro-gamepad input and capture ownership into the existing input-action path. Covers FR-004.
- [x] T004 Implement focusable pairing, play and pause controls with neutral input, resume, stop and disconnect. Covers FR-005 and FR-008.
- [ ] T005 Verify simulator and hardware input, focus, recovery and release scenarios. Covers SC-001 and SC-004.

## Apple Vision Pro

- [x] T006 Add the window and full Immersive Space presentation using the shared portable runtime, one live world and generation-safe replacement. Covers FR-006 and FR-007.
- [ ] T007 Verify simulator and physical-headset entry, interaction, exit and replacement, including window-only fallback. Covers SC-002 and SC-004.

## Handoff

- [ ] T008 Localize both apps and update the Mirror and immersive guides. Verify the input and spatial examples, DocC links, offline catalog and localization.
- [ ] T009 Verify discovery and direct routes, logs, interoperability and reconnect. Covers SC-003.
- [ ] T010 Converge changes with the approved spec, run Ada review checks and obtain independent review of the final code and evidence.

## Validation evidence

- The stock `AdaMirror-tvOS` Xcode scheme built for arm64. Its app was installed on the tvOS 26.5 simulator. Six-digit pairing, Bonjour advertisement, deployment, Stop, redeployment and returned game logs were observed. The earlier smoke build also exercised a native AdaScript entry view and the Russian pairing screen. Physical Siri Remote input remains unverified.
- The final visionOS smoke package compiled against SDK 26.5 and ran on the visionOS 26.2 simulator. A fresh install paired and ran the native AdaScript entry view twice, with Stop between runs. A preceding package used the same WindowGroup and runtime to deploy a 3D startup scene, return the game log and show Enter Immersive Space. The isolated SDK build used local host build tools and omitted the icon, which requires the matching simulator runtime for asset compilation. Immersive entry, tracking and pinch on a headset remain unverified.
- All ten PlayerConnect Swift tests passed. The Stop-during-deploy regression has Red, Green and Refactor evidence. The setup in the user guide passed strict AdaScript validation. Localization, documentation guide links, the offline catalog and whitespace checks passed.
- Independent focused review found no remaining code-level findings after the corrections. Full Review and Done require physical-device and LAN evidence, the applicable documentation build and the complete contribution validation profiles.
