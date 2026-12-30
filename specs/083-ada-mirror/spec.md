# Ada Mirror for Android and the shared preview experience

**Work item** 083-ada-mirror · **Created** 2026-12-30 · **Status** Draft for approval

A developer should be able to open Ada Mirror on a phone, choose it in Ada Studio and play an AdaScript game locally on that phone. Ada Mirror is the new public name of the remote preview companion formerly called AdaPlayer.

## Clarifications

### Session 2026-12-30

- Q: Should Android have a separate app that runs games from Ada Studio? → A: Yes, include the standalone Android app.

## User Scenarios & Testing

### 1. Play on an Android device (P1)

The first priority is a real game running on the target device. Test with a touch-responsive AdaScript scene that writes a recognisable log message.

1. With Studio Mobile installed, opening Mirror from its own launcher entry goes straight to pairing. Studio Mobile and its data remain independent.
2. On the same trusted network, choose Ada Mirror beside Run in desktop Studio. Select the phone and enter its six digits on the computer. Connect and Run opens the scene on the phone and sends logs back to Studio.
3. Tap the scene to change a visible object. Change the project in Studio and run again. The updated content replaces the first run. Stop returns to a paired screen. Running again needs no new code.

### 2. Know what to do next (P1)

The connection screen must work without a separate tutorial. Test it independently by opening the companion in English and Russian, then changing the connection state.

1. A ready phone displays its name, a prominent code in two groups of three, the next Studio action and a usable local address when available. Refresh invalidates the previous code.
2. Paired, loading and running states hide the code. While playing, the game fills the screen with a compact accessible disconnect control inside the safe area. Disconnect stops play and returns to a fresh code.
3. A network failure explains what to check and offers Retry. A failed transfer explains the problem and lets the same paired editor retry a valid project.

### 3. Find the renamed companion (P2)

Existing users should recognise the same destination after updating. Open an existing project saved with the remote player selected, then connect to an existing supported companion. The destination, pairing dialog and session feedback say Ada Mirror and the saved selection still works.

### Edge Cases

- A wrong or expired code, an unpaired command or a second editor cannot replace the active game. An invalid project cannot install files outside its private session.
- Connection loss, backgrounding and closing end the session. Returning to the foreground creates one new listener with a new code. Rotation alone preserves a live session. Late callbacks cannot restore a retired game or code.
- A discovery failure leaves direct connection available while listening. A startup failure displays no unusable code. Duplicate device names are distinguishable by endpoint. Long names and large type must leave actions reachable.

## Requirements

### Functional Requirements

- **FR-001** Provide a separate Android app for phones and tablets with its own launcher, private data and foreground receiver. Starting it requires no Studio account, project browser or cloud setup.
- **FR-002** Discover receivers on the local network from Windows and macOS Studio. Support direct address and port entry on both desktops. Require the current six digits on either route. Allow one editor and a 15-second pairing deadline per incoming connection. Keep the listener available after rejected attempts.
- **FR-003** Run portable AdaScript projects locally with scene assets, touch input, bounded log return, replacement, Stop and Disconnect. Reject native-only projects on both ends. Retain the existing file count, size, path and message checks. Remove retired session files after use.
- **FR-004** Apply the shared design below to Android, iPhone, iPad and desktop preview mode. Localise instructions, statuses, errors, actions and accessibility names in English and Russian. Never show a stale connected status after disconnection.
- **FR-005** Use Ada Mirror for visible companion branding, app names, desktop destinations, dialogs, output and guides. Existing projects, installations, discovery and diagnostic invocations remain compatible.
- **FR-006** Distinguish readiness, pairing, loading, running, paired idle, failed deployment and network errors. Keep refresh, retry and disconnect specific to their state. Preserve the difference between stopping a game and ending a connection.

### Key Entities

A receiver advertises a name and a local endpoint. A temporary pairing grants one Studio session permission to send projects. Each deployment is a fresh snapshot of project metadata, AdaScript sources and game resources. Codes are transient and stay out of logs and saved preferences.

## Success Criteria

### Measurable Outcomes

- **SC-001** On an Android emulator and an ARM64 phone, demonstrate launch, pairing, visible touch response, returned log, two distinct runs, Stop, Run again and Disconnect. Report each platform separately.
- **SC-002** Demonstrate automatic discovery on a real LAN and fallback by address. Confirm wrong, expired and refreshed codes launch zero games. Reconnect after backgrounding and network loss. A forwarded emulator port proves only the direct route.
- **SC-003** Show the three illustrated states, loading and gameplay in both languages. At 320 logical units wide, normal phone size and tablet width in both orientations, all six digits and actions remain readable and reachable at default and enlarged text sizes. No overlap, clipped controls or lost focus.
- **SC-004** Verify saved destination selection, older companion interoperability and the renamed user journey on Windows and Apple hosts. Check the existing mobile editor, local Play and ordinary Android export still open their intended targets.

## Assumptions

The app is for developers on a trusted LAN. The existing transport is unencrypted. Explain this before users share projects. No internet relay, screen streaming, native Swift compilation on the device, background server, store publication or browser runtime rebrand is included.

## AdaEngine Design

### Scope and ownership

The current Android entry in `Editor/Sources/AdaEditor/Platforms/Android` starts Studio Mobile. The companion entry and listener currently cover Apple and Windows. The separate APK keeps the mobile editor independent and follows the existing iOS companion model. Renaming Studio's APK would leave the receiver missing.

- **App boundary.** Android packaging belongs to Editor/Platforms/Android and Editor/Package.swift with the existing engine packaging tools. Provide an independent org.adaengine.player app for arm64-v8a and x86_64. Start the shared player with its resources and runtime, without Studio services. Android foreground and recreation events govern listener lifetime.
- **Transport.** Editor/PlayerConnect owns the receiver and existing version 1 protocol. Android needs a foreground TCP listener and local service advertisement compatible with _adaplayer._tcp. Preserve framing, the 4,096-file and 64 MiB snapshot limits, 96 MiB message bound and validated installation. Keep transport and preparation off the UI thread. Maintain current Apple and Windows interoperability.
- **Runtime.** Editor/Sources/AdaEditor/Player owns the shared pairing screen, editor dialog, snapshot preparation and runtime view. Validate portable AdaScript explicitly on both ends. Replace the receiver's iPad-only assumption with the actual Android destination for Android. Preserve existing Community packaging and resource paths.
- **Compatibility.** Keep the iOS bundle ID, AdaPlayer-iOS scheme, --ada-player flag, persisted player identifier and automation identifiers. Align display names, plist, XcodeGen and release metadata. Keep browser preview, Window Play, Android APK export and embedded Studio Play separate.

### Visual proposal v1

[Rendered pairing, paired idle and network recovery screens](preview.png) · SHA-256 f47d84606b61c178eb210161a0a6ceb126136a5d88c5f35a7664f3c3923f529d

Use Studio's mobile Play header and button treatment, Android Studio's device pairing hierarchy, the AdaUI editor theme, bundled title and mono fonts, system text and Material Symbols. The mock shows illustrative data. Place the device name in the header, one action near the bottom and the primary state at the centre. Use a short progress message while preparing a scene. The paired idle illustration applies after Stop. Initial pairing with Run proceeds directly to loading. Never fabricate a device address.

Use safe areas, scroll on short screens, constrain the reading width on tablets and keep touch targets at least 48 dp on Android and 44 pt on iOS. Use semantic buttons, visible focus, pointer feedback, disabled busy states and text alongside status icons. Desktop Studio keeps its existing device picker, with a scrollable device list, a six-digit field, a direct address option and localised errors.

### User documentation and evidence

Update Sources/AdaEngine/AdaEngine.docc/Articles/Guides/PlayerPreview.md for developers and retain its topic link in Sources/AdaEngine/AdaEngine.docc/AdaEngine.md. Link the guide from Articles/Studio/StudioBuildExport.md and correct Articles/Studio/StudioAndroidMobile.md. Keep Documentation/DocCTheme/guides.json and the generated offline catalog consistent. Cover installation, trusted networks, direct address fallback, limits and recovery. Verify a sample with a tap, visible change, log, redeploy and Stop. Run the DocC build, scripts/check-docc-guides.py, offline documentation regeneration and its --check, plus Studio localisation checks.

Require production-path tests, actual rendered screenshots and device evidence for the claimed platforms. Record unavailable checks as blocked. A passing package test alone cannot establish Android play.
