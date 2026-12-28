# Feature Specification: Native runtime extensions

- **Work item** `077-native-runtime-extensions`
- **Created** 2026-12-28
- **Status** Draft for approval
- **Input** Let a game project install independently built native extensions from a ZIP under `extensions/` and use their APIs without rebuilding AdaEngine. Build the GDExtension-style runtime capability first.

## User Scenarios & Testing

### User Story 1 — Call a new API from a game (P1)

As an AdaScript game developer, I can install a native extension into my project, enable it, and call its documented functions in Window Play using the Ada Studio build I already have.

**Why this priority.** It proves that the project can obtain game functionality from an independently built extension.

**Independent test.** On Windows x64, install a reference extension ZIP into a temporary project and call its exported score function from an AdaScript system.

1. **Given** a compatible package, **when** a developer installs it, **then** Studio lists its identity, version and availability for that project. Its status is disabled.
2. **Given** an installed package, **when** the developer reviews the native-code prompt, approves it and enables the extension, **then** its API is available to the project in completion and Window Play.
3. **Given** an enabled extension, **when** a script calls a declared function with incorrect argument types, **then** Studio reports the type error without running the native code.
4. **Given** two compatible extensions with distinct IDs, **when** a script imports both and calls functions with the same short name, **then** each import dispatches to its own extension.

### User Story 2 — Ship the same extension in a Windows build (P1)

As a game developer, I can export the project and run it with the same extension API on a Windows machine that has no Ada Studio installation or developer SDK.

**Why this priority.** A runtime extension must work wherever the supported game build runs.

**Independent test.** Export a game using the reference extension, move the entire output to a different directory and run it with a different working directory.

1. **Given** an enabled and approved extension, **when** Studio exports the game, **then** the exported game contains the pinned extension files for Windows x64 and returns the same result as Window Play.
2. **Given** an installed but disabled extension, **when** a game with no import of that extension is exported, **then** its native files are absent from the output.
3. **Given** an existing working export and an extension that fails validation, **when** export is requested again, **then** Studio identifies the extension and the reason and preserves the working output.

### User Story 3 — Control which native code runs (P2)

As a project maintainer, I can see exactly which package I am enabling, approve changed packages explicitly, and remove an extension through the project.

**Why this priority.** Native extensions run with the game process's rights, and projects can be copied or shared.

**Independent test.** Install a reference extension, update it, copy the project to a clean Studio profile, and check its approval state and runtime results.

1. **Given** a copied project with an enabled package, **when** the recipient opens it, **then** Studio identifies that package as requiring approval on this computer. Window Play and export wait for approval of the selected bytes.
2. **Given** a working enabled version, **when** an update is invalid or its approval is declined, **then** the previous version and its state survive.
3. **Given** a project with an installed extension, **when** the developer disables or removes it, **then** the next launch keeps its code inactive. Any remaining imports receive a diagnostic naming the extension.
4. **Given** an archive or project folder with an extension, **when** Studio previews the ZIP, scans the project or checks a script, **then** the extension's native code has not been executed.

### Edge Cases

- Report an actionable error for an invalid path, archive link, duplicate package ID, file in conflict, malformed API declaration, unavailable platform, incompatible interface version, absent entry point, or failed initialization. Report runtime initialization failures from the game process in Studio Output.
- Reject an extension whose import path conflicts with a game source or locked AdaScript library. Keep resolution deterministic when multiple extensions are enabled.
- Fail the affected game launch before user startup code if an enabled extension cannot initialize. Dispose of earlier initialized extensions as that launch exits. Studio can start a fresh Window Play session after the cause is fixed.
- Use a stable package snapshot for an active session. Changes to package files, activation, or installation take effect at the next launch. Disallow replacement of an in-use package within Studio.

## Requirements

### Functional Requirements

- **FR-001.** A project can install, inspect, enable, disable, update, and remove native runtime extension ZIPs using Studio. Installation and replacement are transactional and affect only package-owned files.
- **FR-002.** Package identity, version, API description, supported targets, and loadable files are declared in a machine-readable manifest. The same package format can be distributed as a standalone ZIP by its author.
- **FR-003.** Studio persists the project's selected extension versions and enabled state separately from approval on the current computer. Approval applies to a specific project, package identity, and validated content. A replaced or modified package requires review before execution or export.
- **FR-004.** An enabled, compatible extension exposes its typed, namespaced API to AdaScript. The same declaration drives checking, completion, launch and dispatch. A script import resolves to one package and module.
- **FR-005.** Only the dedicated game process initializes native extensions. The runtime validates compatibility before calling a package entry point, initializes extensions before gameplay, and shuts them down on normal stop.
- **FR-006.** Window Play and portable Windows export use the same runtime extension contract. Export includes enabled and approved extension files pinned to the target, with reproducible relative paths and no workstation-specific approval data.
- **FR-007.** Studio refuses unsafe or ambiguous packages and reports a specific cause. Project browsing, archive inspection and static language tooling work on validated metadata without loading executable payloads.
- **FR-008.** Existing projects without native extensions retain their launch behavior. Existing Studio Tools and built-in runtime plugin configuration keep their package and API contracts. The standalone Steamworks specification supersedes preview compatibility.

### Key Entities

- **Native runtime extension.** A package with a stable ID, version, compatibility declaration, API declaration, and per-target payload.
- **Project selection.** The installed, pinned packages and their enabled states. Copying it preserves reproducible selection.
- **Local approval.** The developer's approval of the precise content for a project on the current computer.
- **API declaration.** Named functions with parameter and result types, documentation, and stable callable IDs.
- **Game extension session.** The set of approved packages resolved for one game process and its lifetime.

## Success Criteria

### Measurable Outcomes

- **SC-001.** One frozen Windows x64 build of Studio and its player runs two ZIPs built outside AdaEngine. An AdaScript scene uses both APIs and returns two expected, distinguishable results without changing the engine or player binary.
- **SC-002.** Both APIs work in Window Play and in a relocated standalone export with a different working directory and no developer SDK. A disabled package contributes zero files to the export.
- **SC-003.** The same invalid call is diagnosed by project checking and Studio language tooling. An instrumented package records zero native initialization calls during installation, indexing, compilation and in-editor scene preview.
- **SC-004.** A corrupt update preserves the previous package, a corrupt export preserves the previous game build, and a copied project cannot run or export an enabled native package without local approval.
- **SC-005.** The installed game's recorded initialization and shutdown each occur once per normal Window Play session. A second session starts cleanly. The baseline project and the Steamworks 1.x flow pass their applicable Windows regressions.

## Assumptions

- The first version serves Windows x64 interpreted AdaScript games in Window Play and portable Windows export. AOT and SwiftPM game targets, other operating systems, editor-process extensions, and the separate authoring model for script or editor add-ons are later work.
- Direct distribution and local ZIP installation are the initial distribution path. Native Asset Store publishing and automated approval require a separate marketplace policy. The package format is independent of where the ZIP is obtained.
- First-version authors build their native binaries separately with a C-compatible toolchain. The reference packages use original test code and require no Steam account or proprietary SDK.

## AdaEngine Design

### Existing contracts and ownership

- Keep native runtime extensions separate from the precompiled Swift `Plugin` registry, its presets, and platform overrides in [ADR-0009](../../Documentation/ArchitectureDecisions/0009-adascript-runtime-configuration.md). Reuse its separation of validated project metadata and game startup.
- Follow the design principle of [ADR-0010](../../Documentation/ArchitectureDecisions/0010-adascript-native-adaui-extension-registry.md) by separating static signatures from executable implementations. This proposal supplies a Windows game-only execution and distribution contract. The ADR's AdaUI factory and host restrictions continue to apply to AdaUI.
- Studio owns package validation, local approval, project controls and atomic export. AdaScript compiler and language tooling consume the same resolved declarations. A reusable game runtime owns dynamic loading, ABI dispatch and lifecycle.
- The [standalone package design](../079-steamworks-native-extension/spec.md) extends the public contract with generic settings and runtime context. Its preview retirement supersedes the earlier compatibility decision.
- Record the accepted runtime extension contract in its own architecture decision, linked to ADR-0009 and ADR-0010.

### Project package and API model

- Install a versioned manifest, declarative API, and platform binaries into `extensions/<package-id>/`. Installation requires a native-runtime manifest and records the exact package identity, version, file inventory and contents for launch and export. A manifest found by directory scanning cannot activate a package.
- Reuse the local ZIP entry point and transactional install conventions. Select package-specific limits and a file allowlist for native payloads. Validate paths, counts, expansion sizes, file ownership and Windows path aliases before committing. A manifest cannot point to an arbitrary host path or prescribe build commands.
- Resolve `@<package-id>/api.ada` via the existing AdaScript package import convention. Build a deterministic callable module from validated metadata. Use one authoritative copy of the metadata in the installed or staged project. Detect collisions with authored and library modules before compiling, and resolve the selected package version at the project level.

### Runtime contract and trust

- Use a versioned C ABI with one documented entry symbol and sized tables for version negotiation. Model extension context as an opaque handle. Limit values to booleans, fixed-width numbers, UTF-8 strings and an empty result. Define error handling and string ownership explicitly. The initial API consists of typed functions and a serialized lifecycle, with a frame callback where a package needs asynchronous native service polling.
- Dispatch calls through the registered package and callable ID while the owning game session is alive. Verify the DLL's advertised ABI and API identity before publishing any functions to the VM. Keep libraries loaded for the life of the game process. Apply changes through a new process.
- Use the Windows child player for execution. An existing editor preview that runs inside Studio reports that the extension requires Window Play. Resolve only declared payloads by checked absolute paths and limit host-controlled dependency search to package and allowed platform locations. Private dependencies must be declared beside the target library. Reject conflicting DLL names in the resolved package set and the known player runtime. [Windows library loading](https://learn.microsoft.com/en-us/windows/win32/api/libloaderapi/nf-libloaderapi-loadlibraryexw)
- Treat a local native package as executable code from its author. Require explicit, machine-local approval for the validated content before activation, replacement of an active package, or export. Check the same content snapshot at load time. Local packages can be unsigned. Exported games rely on the game publisher's distribution trust and verify their packaged inventory. Game child execution keeps native code out of the editor process and provides no operating-system sandbox.
- This borrows [GDExtension's manifest and per-target library model](https://docs.godotengine.org/en/stable/engine_details/engine_api/gdextension/gdextension_file.html). The initial Ada boundary exposes callable game APIs. It does not expose Swift engine object layouts, editor docks, custom ECS component types, or arbitrary engine class registration.

### Studio interaction proposal

Use the existing ZIP picker and a Native Extensions section under Project Settings → Runtime. List installed packages with name, ID, version, target and state. A toggle controls project activation. Enabling or replacing an approved package with different bytes opens a confirmation that identifies the package and explains that its code runs with the game's rights. Cancel returns focus to the initiating control. Missing approval and incompatible package states name the corrective action. Reuse the existing Windows Studio settings controls, theme and font. Localize the panel and diagnostics in English and Russian and verify long names, narrow layouts and keyboard focus.

![Native extension approval and project runtime states](native-extension-proposal.png)

Rendered proposal SHA-256 `b8c83430c8039bcb424578c0e93161ac5b71342f96adc16c5f40d54e01de90c8`.

### Documentation and acceptance evidence

- Author `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNativeRuntimeExtensions.md` for extension authors and game developers. Link it from the AdaEngine DocC Topics and Studio guide. Add its offline entry in `Documentation/DocCTheme/guides.json` and regenerate the Studio documentation catalog.
- Ship a minimal buildable C extension and AdaScript consumer. Demonstrate packaging, enabling, calling a typed function, and using the export on another path. Cover limits of v1, local native-code approval, and distribution responsibilities.
- Run the repository's DocC guide and offline checks, and execute the documented sample on Windows x64. Exercise the actual install, local approval, Window Play, language tooling and relocated export paths against the criteria above. Record Windows Studio visual verification before review.
