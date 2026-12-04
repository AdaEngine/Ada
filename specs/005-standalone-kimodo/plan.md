# Implementation plan

[Approved specification](spec.md)

## Technical approach

Use the existing ZIP reader, Ed25519 verification, Studio Tools sidebar, animation workspace and managed process runner. Give executable animation extensions their own signed manifest version. The manifest declares a plugin ID, publisher key, platform, compatible Studio version, worker entry point and hashes for every package file. It also declares the supported localized form, progress and error strings. The user reviews the publisher fingerprint and permissions before enabling the installed version for the project. Updates require the pinned publisher key. Leave project-local AdaScript execution unchanged.

Store verified releases by plugin ID and version and switch the active version after successful verification and staging. Check the installed payload again before launching the declared worker. Accept only bounded regular package files and fixed host arguments. Preserve the existing package and active grants when an update fails. Cancel jobs on revocation, uninstallation and project closure, and ignore results from stale jobs or versions.

Use a bounded job directory for a versioned JSON request and response. The host writes the identifier, authorized target binding and form values. The worker emits job-tagged progress events and writes one `AnimationLibraryClip` using target node IDs. The host validates the returned clip with a trusted copy of the originating binding and the existing animation limits. The originating project, model, rig and destination revision must remain current before preview or save. Show the draft in the existing viewport and use the authoring service for a restricted save operation. Keep previous playback information for discard.

Move Kimodo's localized form description, launch checks, worker model protocol and retargeting to the plugin repository. Port the engine's SOMA retarget math to the worker with tests based on the same poses. Keep the existing model cache paths and Windows/WSL deployment. Ship a new ZIP contract and remove the old built-in Kimodo panel, installer, runner, model decoder, provider strings, release key injection and tag handling from the AdaEngine repository. Update the accepted design and the two user guides to describe the replacement.

## Project structure

- `Editor/Sources/AdaEditor/StudioTools/` hosts the neutral package, worker lifecycle and panel. Existing editor commands initiate installation and the existing Studio Tools sidebar shows installed providers.
- `Editor/Sources/AdaEditor/Animation/` owns checked draft preview and authoring save. `Sources/AdaAnimation/` retains portable animation types and removes the SOMA-specific adapter.
- `Kimodo-Motion-Plugin` owns the provider resources, worker and signed ZIP. It is an independently tested checkout.
- `Editor/Tests/AdaEditorTests/` covers a signed fixture provider with a different ID and publisher, artifact validation, process lifecycle and safe preview/save.

## AdaEngine validation

Register each source and test path before editing. First reproduce signed ZIP behavior with a provider other than Kimodo using the production package path. Capture Red, Green and Refactor logs for package validation, stale and cancelled jobs, clip validation, and save through the normal editor path. Run plugin packager and retarget tests against generated fixtures and compare rest/rotation/translation cases to the former SOMA path. Run the existing Ada contribution checks and clean Windows Studio generation and export. Use a staged distribution to exercise both languages, narrow and normal layouts, and the reference two steps and right-hand wave. Check saved playback after uninstall and with the ordinary runtime. Run the offline guide generator and check on [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md) and its [Editor Guide](../../Editor/Documentation/EditorGuide.md) entry. Supply both repository diffs, the rendered evidence and reports to an independent reviewer before Done.
