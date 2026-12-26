# Feature Specification: Install Android builds and run OpenXR projects from Ada Studio

**Feature Branch**: `codex/openxr-vr` (work item `061-studio-openxr`)

**Created**: 2026-12-22

**Status**: Draft for human approval

**Input**: Install builds from Studio and add project controls for OpenXR and hand tracking.

## Clarifications

### Session 2026-12-22

- Q: Which applications should this support? → A: Existing APKs and the user's own 3D Studio projects in AdaScript and Swift with OpenXR.
- The first headset is Meta Quest 3 or 3S. PICO 4 is the second packaging profile.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Install a ready APK (Priority: P1)

With a project open, select Android and a connected device in the existing Run Destination menu. Choose **Install APK…** and select a local APK. The destination is visible before choosing the file. Choosing the file authorizes installation on that device only. Keep the application closed after installation.

**Why this priority**: Test an existing build on the headset without setting up a compiler.

**Independent Test**: Install the signed OpenXR Room preview on the selected headset from Studio with the build toolchain unavailable.

**Acceptance Scenarios**:
1. **Given** two devices, **When** the user chooses the second and selects a file, **Then** only that device receives the unchanged APK and Studio reports the outcome.
2. **Given** a disconnected or unauthorized target, **When** installation is requested, **Then** explain how to reconnect or authorize. Never substitute another target.

### User Story 2 - Configure the project (Priority: P1)

**Why this priority**: Make input and package choices reproducible for each project.

**Independent Test**: Save different settings in two projects, switch build targets and reopen both.

**Acceptance Scenarios**:
1. **Given** an existing project, **When** settings open, **Then** Android VR is off. Turning it on offers Quest or PICO, hand tracking, hand grab and controller vibration.
2. **Given** hand tracking is off, **When** saving, **Then** hand grab is inactive. Re-enabling tracking restores its saved preference. Neither setting changes controller grabs.

### User Story 3 - Run my scene in the headset (Priority: P1)

**Why this priority**: A successful install should let the author test the game they made.

**Independent Test**: Export and run a 3D AdaScript scene with a scripted moving object and a Swift OpenXR game, each with a distinct scene asset.

**Acceptance Scenarios**:
1. **Given** a compatible project, **When** the user exports, **Then** the selected profile produces an immersive ARM64 APK even without a headset.
2. **Given** an authorized headset, **When** the user presses Run, **Then** Studio builds, installs and starts that project and confirms its first immersive frame. Stop ends only this run.
3. **Given** a flat-only Swift entry or incompatible project, **When** the user requests VR, **Then** show the missing requirement with a link to the example before installing anything.

### Edge Cases

Cover cancelled file selection or builds, missing device tools, revoked authorization, signature mismatch, insufficient space, startup timeouts, profile mismatch, unavailable hand tracking and loss of focus. Show retry guidance and keep the last successful export. Never uninstall applications, clear data, grant permissions automatically or silently fall back to a flat player.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** Standalone desktop Studio on Windows and macOS must share the existing Android destinations, refresh action, operation progress, cancellation and output. Install APK needs only device tools and a readable APK. Verify the selected device again after the picker closes. Reuse normal update installation. No auto-launch, rebuild, signing or project edits for this action.
- **FR-002** Add a project-wide OpenXR page with Save Project Settings. Default VR off, Quest profile, tracking on, hand grab on and haptics on when VR is first enabled. Disable dependent controls without discarding choices. Use saved settings for subsequent Android builds. Warn before a build with unsaved changes. Never persist serials or machine tool paths in the project.
- **FR-003** Apply headset-specific launcher configuration, verified loader and license, and optional hand declarations only to immersive builds. Limit immersive Run to connected physical ARM64 devices. Reject known mismatches. Leave normal Android export, emulator use, desktop Play and the separate Windows SteamVR application unchanged.
- **FR-004** Tracking off must omit hand permissions and features and skip tracker creation. When available, tracking on supplies joints and switches automatically per side. With grab off, retain poses and gestures while suppressing automatic pinch and fist grabs. With vibration off, send no pulses. Controller input stays available. Settings do not rewrite existing APKs or change device preferences.
- **FR-005** Export the selected AdaScript 3D entry scene, project assets, gameplay scripts and supported plugins. Preserve gameplay updates once per frame with two headset views. Use the entry camera as the initial tracking reference without a third active game view. Reject unavailable requirements explicitly. Keep the project's own content, with no sample-room substitution.
- **FR-006** Support Swift projects declaring an immersive OpenXR entry. Preserve source files, selected product and dependencies. Provide a buildable minimal Swift example. Do not silently convert arbitrary windowed apps.
- **FR-007** Keep Export, Run and Install distinct. Run requires fresh startup evidence from this application and reports runtime and script errors separately from installation. Avoid stale success after cancellation or target changes.
- **FR-008** Provide English and Russian UI, keyboard navigation, accessible labels, visible selection, focus and disabled states. Preserve existing settings navigation and Android tools access.

### Key Entities

- Project OpenXR options belong to one project and survive changes of active build target.
- Android destination is the locally selected device. A deployment captures its identity and the chosen file or build.
- The immersive player owns the session and applies saved input policy from startup.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001** With two connected targets, the chosen APK is installed on exactly one, with zero project builds or app launches. Cancellation before installation makes zero changes.
- **SC-002** Both project types preserve settings through save, target switch and reopen. A second project remains unaffected. An old project still produces a normal Android build.
- **SC-003** Both project types produce signed, aligned packages for both profiles. Verify contents with hands enabled and disabled. Disabled hand tracking creates zero trackers and disabled haptics issue zero pulses.
- **SC-004** On Quest 3, both games display the authored scene in stereo, survive a menu round trip and stop cleanly. Verify hands, controllers and hand-grab suppression separately. Record PICO 4 results separately. Missing hardware remains unverified.
- **SC-005** Exercise both languages at narrow and normal widths with keyboard and pointer, including the open dropdown, dependent settings, missing device, busy, failure and success states. No clipped actions or lost selection.

## Assumptions

This extends the Android workflow from standalone Studio. The existing PC VR build remains available separately. New PC packaging, browser and mobile Studio controls, store submission, new inspector components, a general AdaScript joint API and XREAL AURA are outside this improvement. OpenXR runtime support and device authorization remain prerequisites for headset testing.

## AdaEngine Design

### Ownership and compatibility

Use the OpenXR contract in [059](../059-openxr-vr/spec.md). Keep optional project metadata in `.ada/project.json` outside the target-specific runtime snapshot. Omitted metadata preserves old defaults. Keep the SDK and ADB locations in Build & Export. Share the existing Android tools and exporter across native and Windows WSL builds. Use executable argument arrays and exact device targeting. Keep package contents local and exclude signing secrets, hand samples and identifiers from shared diagnostics.

Studio's generated AdaScript player starts the immersive host with the project's asset and script setup. The Swift player provides an immersive Android entry using `AndroidRuntime.startImmersive` and `OpenXRHost`. One saved configuration controls packaging, tracker startup and input delivery through AdaOpenXR and COpenXR. Preserve the existing standalone command-line defaults. Use a staged compatible engine, SAGA and verified SDK. Report missing prerequisites instead of modifying global tools.

### Visual proposal

[Rendered settings and Android destination menu](preview.png). The two adjacent views illustrate separate Studio surfaces. Follow the existing settings tree, footer and Android Studio device-selection pattern. The illustration shows a configured project with vibration turned off. Use native AdaUI controls, existing theme, fonts and Material Symbols. Show the selected device and actionable status in the menu. Keep the install action disabled while busy or without an authorized destination.

### Evidence and user documentation

Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAndroid.md`, `StudioBuildExport.md` and `Articles/Guides/OpenXRVR.md`. Cross-link from existing AdaEngine.md Topics and verify the offline Studio guide. Walk through installing OpenXR Room, configuring each profile and running both user examples. Verify guide inventory, offline sync, DocC conversion, focused project and deployment tests, real staged exports and rendered Studio controls. Distinguish simulated checks from headset evidence.
