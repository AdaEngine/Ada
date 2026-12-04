# Separately installed Kimodo plugin

**Status** Draft for approval

**Created** 2026-12-04

## User scenarios and testing

### Install Kimodo when needed (P1)

A Studio user on Windows x64 or Linux x64 downloads the signed Kimodo ZIP for their system, installs it through the extension host, and explicitly enables it for the current project. The installed AdaScript tool registers its panel in the Plugins menu. Generation runs on the same operating system as Studio. Windows users can install, configure, and run the tool on a machine without WSL. Disabling or uninstalling Kimodo removes its menu entry and panel. A mismatched, tampered, or incomplete update leaves the previously installed release available.

### Generate and save a clip (P1)

With a supported humanoid open in Animator, the user opens Kimodo from Plugins, enters a description and duration, and starts generation. Studio keeps the model and Animator visible. The extension previews a successful result on the open model. The user can discard it or save it as an editable `.animlib` clip. The saved clip opens and plays after Kimodo is removed, including in an exported game.

### Recover from a failed or stale job (P2)

The panel provides the current stage and a Cancel action. A recoverable failure shows the corrective step and preserves input for retry. Cancellation, disabling the tool, closing the project, or changing the target invalidates pending results. A job that finishes for a stale target cannot change the active preview or save a clip. Discarding an unsaved preview restores the prior playback state.

## Requirements

- **FR-001** The separate [Kimodo Motion Plugin](https://github.com/AdaEngine/Kimodo-Motion-Plugin) owns its release package, AdaScript entry point, `.ui` file, localization, panel behavior, setup diagnostics, Python launcher, model settings and all SOMA decoding and retargeting. The extension ships independently of AdaEngine and Ada Studio.
- **FR-002** Stock AdaEngine and Ada Studio build and run independently of Kimodo. Studio owns the provider-neutral extension host and the existing rig, animation library, playback, and editing APIs. The host requires no provider key, release version, executable, Python installation, model, or SOMA API.
- **FR-003** The tool declares its placement using `@tool` and registers its own `.ui` through Studio Tools. The panel names the current target model and exposes a movement description, duration from 1 to 10 seconds with a default of 4, cancellation, progress stages, errors, and preview/save actions. Primary actions remain reachable in a narrow pane. The package supplies English and Russian strings and uses Studio controls and typography. A clean install has no Kimodo entry in Animator.
- **FR-004** The plugin receives only the explicitly authorized data for the current target rig and returns a bounded clip in a Studio animation format. Studio validates target identity and revision, rig binding, finite track data and output limits before previewing or saving. Studio owns the viewport and library writes. The plugin cannot write the library directly through the extension API.
- **FR-005** Signed packages declare host compatibility and authorized capabilities. Studio verifies the publisher and payload, stages updates before activation, and binds jobs to their installed version and originating project and model. The host can run only the declared worker of an enabled package with the job data it is permitted to receive. General process execution by project AdaScript is outside this scope.
- **FR-006** Existing `.animlib` files remain readable and editable across package upgrades and platforms. An update from the same publisher retains the plugin ID and requires consent for the new signed release. Incompatible packages receive an actionable compatibility message. Platform-specific Python environments and compiled dependencies are provisioned separately. A usable model cache already on the host can be reused by the plugin.
- **FR-007** The plugin publishes separately signed `windows-x64` and `linux-x64` ZIPs from the same source revision. Each includes its host launcher, target-specific Kimodo wheel, and dependency lock. Both use the same AdaScript, `.ui`, localization, job protocol, pinned SOMA model, Python generation, and retargeting. The plugin owns dependency provisioning, GPU and driver diagnostics, local text encoding, and Hugging Face setup guidance in English and Russian. Authentication uses the user's Hugging Face configuration on the operating system where Studio runs.
- **FR-008** Studio accepts a signed native worker only for the current OS and architecture. The host starts the verified entry point with a fixed argument contract and supervises the process tree, with bounded output, progress, cancellation, and a deadline. Spaces and non-ASCII characters in paths work on both platforms. Cancellation, disabling, project closure, switching targets, or installing a new release prevents the old result from being published. Partial provisioning is retryable.

## Success criteria

- **SC-001** Build stock Windows and Linux Studio with the provider absent. Install a signed fixture with a different publisher, tool ID, and panel. Verify the fixture launches on each native host. Verify a signed fixture update changes the panel without rebuilding Studio. Reject the package for the other OS before activation.
- **SC-002** Install the Windows ZIP into staged Windows Studio. With an NVIDIA RTX 4070, generate a fresh four-second clip from the prompt `A person takes two steps forward and waves with their right hand.` Verify actual inference uses CUDA and the worker tree consists of Windows processes. Open the preview, save the `.animlib`, restart Studio, disable the plugin, and verify playback in Studio and in a supported exported player. A sample clip, CUDA readiness probe, or fixture worker does not satisfy fresh generation.
- **SC-003** Exercise tampered updates, missing model authorization, incompatible rigs, cancellation, and model switches. Verify that cancellation ends the job and its children, leaves assets untouched, and prevents stale results. Verify that a project-local script cannot invoke the installed worker or reuse another tool's job result.
- **SC-004** Install the Linux ZIP and exercise the signed launcher and package on native Linux x64 in a standalone Studio build. Verify provider import and decoding of a fixed NVIDIA sample, `.animlib` preview and save through the native extension host, and a useful diagnostic when CUDA or authorization is unavailable. WSL may be useful for development checks but does not substitute for Linux installation and launch evidence.
- **SC-005** Inspect the approved panel and its generation, error, and preview states at normal and narrow widths in English and Russian on both desktop hosts. Verify keyboard focus and that the Animator timeline remains visible.

## Assumptions

- First release targets Windows x64 and Linux x64 on a glibc-based distribution, with Ubuntu 24.04 LTS as the native Linux validation target. Fresh GPU generation acceptance is on the Windows RTX 4070. Account access to the gated text encoder, an NVIDIA driver, and first-run access to dependency and model registries are prerequisites. Use CUDA for motion inference and keep the text encoder on the CPU by default to fit the 12 GB RTX 4070.
- The existing side-by-side authoring workflow, generation parameters, and approved panel layout apply on both hosts.

## AdaEngine design

The host shipped on `main` verifies the signed ZIP and renders a Swift animation form using manifest metadata. The plugin-owned panel replaces that form and its manifest schema. Studio uses the existing `@tool`, `editor.addPanel`, `.ui` bindings and Plugins menu for signed tools. The signed manifest names the AdaScript entry point and the worker and covers both files and all UI and localization resources with payload digests. The tool ID must match the installed package ID. Studio loads UI resources from the verified package directory.

A package-scoped animation capability connects the AdaScript tool to its own declared worker. The tool submits bounded parameters, consumes progress and completion and chooses when to request preview, discard or save. Studio supplies the authorized rig, supervises the job and returns an opaque result handle tied to the package version, project, model and destination revision. The worker's output is validated as a Studio animation clip. The animation authoring service owns playback restoration, preview and checked library writes. The tool receives no process command, environment, filesystem path or access to jobs owned by another tool.

The signed native package contract declares the host OS and architecture, worker entry point, and capability. Studio validates platform compatibility and payload integrity before activation and before launch. The worker starts directly from its verified package directory with one absolute job request path. The file-based request, structured progress, and bounded clip result remain the provider-neutral boundary. Use the existing process abstraction and platform supervision to end the worker and its descendants. When the contract version changes, earlier WSL/form packages fail compatibility with an update instruction. Existing projects keep their assets and grant consent for the replacement release.

Each plugin archive contains a platform launcher and the pinned dependency metadata. The launcher provisions Python and CUDA-enabled PyTorch in a user-owned environment keyed by package release and platform, outside the installed signed payload. It uses the host Hugging Face session and cache, and reports initialization, missing driver support, missing model access, and generation through the same job status channel. The plugin owns the pinned model revision, defaults, cancellation of its preparation work, and SOMA decoding. It passes CLI arguments without shell interpolation. The user can retry after interruptions using already verified downloads.

The approved [panel layout](kimodo-studio-plugin.png) shows the model and Animator beside the panel, with generation, error, and save states. The same authored panel opens from Plugins on Windows and Linux. Setup messages refer to the current host and its Hugging Face session.

Update [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md), its [Editor Guide](../../Editor/Documentation/EditorGuide.md) entry, and the [Studio Tools guide](../../Editor/Documentation/StudioTools.md) for animators and extension authors. Cover native installation, platform package selection, consent, upgrades, troubleshooting, and a working generation example. Update the plugin README with per-host release requirements, first-run downloads, and Hugging Face setup. Verify the fixture and reference example in the required staged distributions and run the offline documentation generator and check.
