# Feature Specification: Run Destination across Studio

- **Work item** `078-studio-run-destinations`
- **Created** 2026-12-28
- **Status** Draft for approval
- **Input** Make the device and simulator picker available in every edition of Ada Studio.

## User Scenarios & Testing

### User Story 1 — Run on a connected device or simulator (P1)

As a desktop Studio user, I can open Run Destination beside Play, see my available devices and simulators alongside local options, select one, and run the current build on it.

**Why this priority.** Selecting a concrete device is the core workflow currently exposed most directly by the macOS picker.

**Independent test.** On Windows with the configured Android tools, connect an authorized device and create an Android virtual device. Open Run Destination from the initial local selection, choose the emulator, and run the example project.

1. Given the Android SDK is configured on Windows, when I open Run Destination from the local selection, then I can choose a discovered phone or emulator directly. Play starts the project on that target and Stop addresses the same session.
2. Given standalone macOS with an AdaScript project and the relevant Xcode tools, when I choose an iOS or visionOS simulator or an authorized physical device, then the toolbar shows its name and Play launches there. Existing generic Build destinations remain available with a Build-only label.
3. Given Linux with the supported Android build SDK and device tools configured, when I open Run Destination and select a discovered Android device or emulator, then Play uses the existing Android build and launch route. Local Linux Play is available from the same menu.

### User Story 2 — Find the Run Destination in every edition (P1)

As a Studio user on a tablet, phone, headset, or in a browser, I can find the destination next to Play and start the project in an available runtime.

**Why this priority.** The entry point should be recognizable across releases, including hosts with a single local preview destination.

**Independent test.** Open a runnable AdaScript sample in each edition, open Run Destination, select the local option, press Play, and observe the project render and respond to input.

1. Given iPhone, Android Studio Mobile, or the iPad mobile workspace, when I open the picker and choose This device, then Play opens the existing mobile project preview. On the full iPad workbench, This device likewise starts an embedded project preview.
2. Given native visionOS Studio, when I select This device, then Play opens the existing local visionOS Play window. In the full native workbench a supported AdaPlayer route also appears where pairing and deployment are available.
3. Given the browser edition, when I choose This browser and press Play, then the existing AdaPlayer preview runs in the current browser. The opt-in legacy web shell exposes the same choice at its own Run control.

### User Story 3 — Recover when a destination becomes unavailable (P2)

As a developer who moves projects between machines, I can see if a destination or its tools are unavailable and choose a working alternative.

**Why this priority.** Running a game is a deliberate action on the chosen endpoint. Device changes must be visible.

**Independent test.** Select an Android device, disconnect it while the picker is open, refresh discovery and try to run. Reconnect it or explicitly select a different endpoint and run again.

1. Given a selected endpoint that disconnects, when discovery completes, then Studio shows the unavailable selection and recovery guidance and does not send Play to a different device.
2. Given tool setup errors, missing permissions, or an empty device list, when I open the picker, then local options remain usable and reachable recovery actions explain how to restore external destinations.
3. Given a build or Play session is active, when I open the picker through any entry point, then the active session keeps its destination and the picker prevents changing it until the session ends.

### Edge Cases

- Waiting for discovery, no matching search results, no external targets, missing SDK or simulator runtime, unauthorized hardware, simulator or emulator stopped, and a selected device disconnected between selection and launch.
- Identical display names, a device reachable by more than one discovery route, outdated asynchronous results, and a platform preference produced on a different host.
- Narrow or touch layouts, long device names, English and Russian labels, repeated open/dismiss, and a picker containing a single local option.

## Requirements

### Functional Requirements

- **FR-001.** Expose Run Destination beside project Play or in the same toolbar overflow on narrow workspaces. Keep a labeled picker even when there is a single destination. Selecting a destination updates the visible selection. Play remains a separate action.
- **FR-002.** Populate the menu from the current host, edition, project compatibility, and discovery state. Show local and existing remote options that the host can use. Group discoverable devices and simulators or emulators in the same picker. Include unavailable rows for known endpoints with an actionable explanation, and distinguish generic Build-only choices.
- **FR-003.** Discover eligible devices on open or refresh without blocking local choices. Display loading, empty, unavailable and error states independently of the local choice. Prevent an outdated discovery result from replacing current state. Distinguish duplicate names with secondary text and resolve selections using stable provider identifiers.
- **FR-004.** Run the current project on the selected endpoint and route Stop to that session. An unavailable or Build-only selection cannot launch. Revalidate before deploying and report a lost endpoint without silently redirecting Play. Starting discovery or changing selection never starts Play, pairs a device, or installs a tool.
- **FR-005.** Preserve the existing saved platform preference and active build-target behavior. Keep device identifiers and discovery state local to the host. A saved platform unsupported on this host may open with the local default, with the original project preference preserved until the user chooses a new persistable destination. A previously selected concrete endpoint remains selected as unavailable during refresh until it returns or the user explicitly chooses another.
- **FR-006.** Use Studio's existing theme, input patterns, and English and Russian locales. Support pointer and keyboard selection, Escape and outside dismissal, focus return, a scrollable list, and a touch presentation with at least 44-point targets. Keep the existing macOS picker features, including filtering, recent Apple destinations, refresh, setup and Build-only choices. Offer a filter where the list has discoverable devices.
- **FR-007.** Apply compatible selection and busy-state rules to the toolbar, the shortcut, and any existing alternative Run Destination entry points. Opening or dismissing the picker must preserve the active build target and document focus on return.

### Key Entities

- **Run destination.** A selectable local runtime, remote endpoint, simulator, emulator, or generic Build-only target with a stable identity, a display name and its supported actions.
- **Destination provider.** A host capability that provides local or discovered choices and reports availability and setup requirements.
- **Run selection.** The current destination for Play, tied to the existing project platform setting or host-local endpoint state as applicable.

## Success Criteria

### Measurable Outcomes

- **SC-001.** Show and exercise Run Destination beside Play or in its overflow on standalone macOS, macOS App Store, Windows, Linux, iPhone, both iPad workspaces, Android Studio Mobile, visionOS, and both browser shells. In each, a compatible sample successfully starts and stops in an offered local destination.
- **SC-002.** With tools configured, exercise both an authorized Android device and an emulator from Windows and Linux, and the existing Android and Apple destinations on standalone macOS. For Apple cover an iOS simulator, a visionOS simulator and a supported physical device. Observe the actual destination and the rendered game; opening the picker or building a package alone does not satisfy this criterion.
- **SC-003.** Exercise missing or unauthorized tools, a disconnected selected device, a reconnect, and delayed refresh results through the normal picker and Play commands. Observe zero launches on an unselected endpoint and working local choices after discovery failures.
- **SC-004.** Verify normal and narrow layouts, focus and keyboard operation on pointer platforms, touch interaction on phones and tablets, and readable English and Russian states. Capture the selected, open, busy and unavailable states in the affected interfaces.

## Assumptions

- Parity means the same Run Destination entry point and useful choices for each Studio host. Xcode-managed iOS and visionOS deployment uses the existing standalone macOS toolchain. This work reuses existing local, browser, AdaPlayer, and host Android execution routes. A remote build service and new device transport are outside this improvement.
- Linux includes the existing Android worker and discovery paths when the prerequisite tools are available. The released support claim requires an end-to-end Linux run. Browser and mobile previews retain their current project format and runtime capabilities.
- AdaPlayer is an external destination only on hosts and workspaces that already support pairing and deployment. The standalone AdaPlayer app itself is a runtime.

## AdaEngine Design

The shared workbench already owns the Run Destination toolbar, platform selection, and play commands. Its device-rich menu is currently restricted to standalone macOS AdaScript. The standard Windows menu reveals Android endpoints only after selecting the Android platform and reopening it. Linux toolbar choices currently list only Linux even though discovery and the Android exporter have desktop Linux paths. iPad's full workbench has a platform picker, but the current iPadOS Play branch stops after compatibility validation. The mobile workspace and browser shells have their own preview entry points.

Extend the shared workbench picker around the existing platform and device services. Bind the phone workspace and browser controls to their existing local preview paths. Use the existing embedded AdaScript runtime for the full iPad workbench's local destination. Keep the native visionOS Play window and existing supported AdaPlayer pairing. Use the browser's own controls and theme. A shared product contract across these workspaces allows each user interface to retain its platform's normal input and presentation.

| Studio host | Options the picker can offer |
| --- | --- |
| Standalone macOS | This Mac, existing Web and AdaPlayer routes, Android devices/emulators with setup, and compatible Xcode-managed Apple devices/simulators and Build-only targets |
| macOS App Store | This Mac and the Web and AdaPlayer routes supported by the distribution and project |
| Windows | This PC, Web, AdaPlayer, and Android devices/emulators using the native Android device tools and configured build worker |
| Linux | Local Linux run and Android devices/emulators with the supported build SDK and device tools |
| Full iPad workbench and native visionOS | This device with embedded Play or the native Play window, and AdaPlayer where supported |
| iPhone, iPad mobile workspace, Android Studio Mobile | This device with embedded Play |
| React Web and optional legacy Web | This browser with the existing preview runtime |

Use the existing macOS destination menu as the visual reference for grouping, selection and compact toolbar alignment. The proposed Windows, Apple, mobile and browser states are in the [rendered mockup](run-destination-proposal.png). Device names in the mockup are illustrative.

Update the user-facing [Build and Export](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioBuildExport.md), [Studio Guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioGuide.md), [Android deployment](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAndroid.md), and [Studio for Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md) where each describes Play. Reuse the studio topics in [DocC navigation](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md) and the existing Studio guide index. The worked example opens an AdaScript sample, selects a configured Android emulator from Windows, runs it, and stops it. Include a short local mobile/browser example. Verify the examples on running builds, check guide links, regenerate the offline catalog, run the offline freshness and DocC guide checks, and validate Web localization on the React shell.
