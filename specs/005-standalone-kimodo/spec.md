# Separately installed Kimodo plugin

**Status** Draft for approval

**Created** 2026-12-04

## User scenarios and testing

### Install Kimodo when needed (P1)

A Windows Studio user downloads a signed Kimodo release, installs it through the extension host, and explicitly enables it for the current project. Its panel appears in Studio Tools. A clean Studio installation shows only the tools already available to that user. Disabling or uninstalling Kimodo removes its panel. A tampered, incompatible, or incomplete update leaves the last working version available.

### Generate and save a clip (P1)

With a supported humanoid open in Animator, the user opens Kimodo in Studio Tools, enters a description and duration, and starts generation. Studio keeps the model and Animator visible. The extension previews a successful result on the open model. The user can discard it or save it as an editable `.animlib` clip. The saved clip opens and plays after Kimodo is removed, including in an exported game.

### Recover from a failed or stale job (P2)

The panel provides the current stage and a Cancel action. A recoverable failure shows the corrective step and preserves input for retry. Cancellation, disabling the tool, closing the project, or changing the target invalidates pending results. A job that finishes for a stale target cannot change the active preview or save a clip. Discarding an unsaved preview restores the prior playback state.

## Requirements

- **FR-001** The separate [Kimodo Motion Plugin](https://github.com/AdaEngine/Kimodo-Motion-Plugin) owns its release package, panel and localization, setup diagnostics, worker launcher, generation protocol, Kimodo model settings and SOMA decoding and retargeting. The extension ships independently of AdaEngine and Ada Studio.
- **FR-002** Stock AdaEngine and Ada Studio build and run with no Kimodo integration or SOMA-specific API. Studio owns a provider-neutral extension host and the existing rig, animation library, playback, and editing APIs. The Windows Studio build does not depend on a Kimodo signing key, package version, executable, or release tag.
- **FR-003** Studio mounts the installed panel through Studio Tools. The panel names the current target model and exposes a movement description, duration from 1 to 10 seconds with a default of 4, cancellation, progress stages, errors, and preview/save actions. Primary actions remain reachable in a narrow pane. Provide English and Russian labels using Studio controls and typography. A clean install has no Kimodo entry in Animator.
- **FR-004** The plugin receives only the explicitly authorized data for the current target rig and returns a bounded clip in a Studio animation format. Studio validates target identity and revision, rig binding, finite track data and output limits before previewing or saving. Studio owns the viewport and library writes. The plugin cannot write the library directly through the extension API.
- **FR-005** Signed packages declare host compatibility and authorized capabilities. Studio verifies the publisher and payload, stages updates before activation, and binds jobs to their installed version and originating project and model. The host can run only the declared worker of an enabled package with the job data it is permitted to receive. General process execution by project AdaScript is outside this scope.
- **FR-006** Existing `.animlib` files remain readable and editable. The current backend-only ZIP needs a replacement release containing the panel and worker contract. Upgrade instructions describe how to reinstall the new package without deleting animation assets or existing model caches.

## Success criteria

- **SC-001** Build and inspect stock AdaEngine and Windows Studio without the plugin. Verify the default distribution contains no Kimodo-specific UI, worker, trust configuration, model assets, or SOMA decoder. A fixture extension with a different publisher and ID exercises the same host contract.
- **SC-002** On Windows, install a release ZIP, enable the panel, and generate two forward steps and a right-hand wave on the reference humanoid. Check the motion in the existing 3D viewport, save an editable `.animlib`, restart Studio, disable the plugin and verify the clip still plays. Verify exported playback through the existing animation runtime.
- **SC-003** Exercise a tampered update, missing model authorization, incompatible rig, cancellation, and a model switch during generation. Verify the error or cancellation leaves saved project assets untouched and later results cannot appear on the wrong model.
- **SC-004** Inspect the rendered Windows panel at normal and narrow widths in English and Russian. Exercise keyboard focus, generation, error and preview states, including the fixed action area. Verify an existing Animator timeline remains visible alongside the plugin.

## Assumptions

- This design treats Kimodo as a separately distributed Studio editing plugin with a worker outside Studio's process. It keeps the Godot reference's side-by-side authoring workflow. A standalone desktop application, additional operating systems, and new motion-generation parameters are outside this revision.
- Initial support follows the current Windows x64, Ubuntu on WSL 2, NVIDIA GPU and supported humanoid contract. The extension owns the model and runtime decision so future backend changes can ship with its own releases.

## AdaEngine design

This changes the ownership in the [accepted Windows extension design](../../Documentation/Designs/kimodo-windows-extension.md). Today the separate repository ships the worker and ZIP. AdaEditor hardcodes the installer, generation command and UI, and `AdaAnimation` owns the SOMA adapter. Move those responsibilities into the external plugin and use the existing Studio Tools sidebar and animation authoring service for the editor integration. The current AdaScript tool host has an animation job API and no worker launch capability. Use a narrowly scoped extension worker contract for signed packages. Keep its process lifecycle and result validation independent of the particular provider.

The rendered [Windows layout proposal](kimodo-studio-plugin.png) shows the plugin mounted beside the model and timeline, with the generation, error and save states. The mockup depicts the active panel after opening it through Studio Tools.

Update [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md) and its [Editor Guide](../../Editor/Documentation/EditorGuide.md) entry. Document the install, upgrade, enable, generate, save and uninstall flows and verify the reference wave example in a staged Windows distribution. Update the external plugin README with the matching release requirements and setup steps. Verify both guides and Studio's offline navigation against the staged package.
