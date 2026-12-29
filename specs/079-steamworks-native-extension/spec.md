# Feature Specification: Standalone Steamworks extension

- **Work item** `079-steamworks-native-extension`
- **Classification** Improvement
- **Status** Approved ownership boundary
- **Scope** Steamworks 1.0.0 for Windows x64 AdaScript games

Steamworks ships as an independently built extension in [AdaEngine/Steamworks](https://github.com/AdaEngine/Steamworks). A developer installs its ZIP through Ada Asset Store or Native Extensions, configures it for the project, and awards achievements using its imported AdaScript API. AdaEngine provides the same extension host, settings, and export behavior to any compatible package.

## User Scenarios & Testing

### User Story 1 â€” Install and configure a project extension (P1)

A developer installs the Steamworks ZIP and opens its settings from the package card in **Project Settings â†’ Native Extensions**. The package describes the Steam App ID and SDK controls. Studio renders them using its shared settings controls. The developer saves a positive App ID, selects the SDK, reviews the adapter and the selected dependency, and enables the package for this project.

**Independent test.** On a clean Windows Studio profile, install the package using each local ZIP entry point. Check the disabled state, missing inputs, cancelled picker, successful approval, and copied-project behavior. Run the same setup with an unrelated fixture package that declares an integer field and developer-supplied DLL. Neither package executes during any of these steps.

### User Story 2 â€” Award an achievement in a Windows game (P1)

The game's AdaScript imports `SteamAchievements` from `@adaengine.steamworks/api.ada`. In Window Play and a Windows export, the adapter initializes Steam, queues the named achievement and reports the result. Gameplay remains available if Steam is closed or the account lacks access.

**Independent test.** Freeze one Studio and player build. Install separately built Steamworks and reference packages and run both in Window Play and a relocated export. Measure `pending` followed by `confirmed` with a fixture and separately verify a published achievement through an authorized Steam test app before public release.

### Edge Cases

- A copied project retains its selected package and portable settings. The recipient supplies missing local dependency files and approves the selected bytes for that project.
- A missing or mismatched dependency blocks activation or export with a package-scoped message. Replacing executable bytes requires fresh consent. A cancelled replacement or failed export preserves the previous working output.
- A Steam client or account error is an adapter runtime status and leaves gameplay available. A missing or invalid Ada extension entry point remains a host launch error.
- A disabled package contributes zero extension API declarations and zero payload files. A script that still imports it receives the ordinary missing-extension diagnostic.
- Unrecognized, unsupported, or malformed settings metadata fails with a generic package diagnostic. Basic packages without configuration continue to work under ABI v1.

## Requirements

- **FR-001.** Publish the free `adaengine.steamworks` package version `1.0.0` from AdaEngine/Steamworks as a ZIP in the Ada Asset Store Tools category. The listing gives the compatible Studio version, Windows x64 scope, license, local SDK prerequisite, and setup guide. The native release uses tag `native-v1.0.0`.
- **FR-002.** The Store and Native Extensions local ZIP flows share installation, project isolation, disabled defaults, explicit content approval, atomic replacement and removal.
- **FR-003.** The host reads optional settings and developer-supplied runtime dependencies from generic package metadata. Portable values are stored under the package ID in project data. Source selections stay local. The host resolves only explicitly selected files or declared safe relative paths within a selected SDK folder. It pins the validated dependency bytes together with the adapter under the existing approval model.
- **FR-004.** The game process receives an immutable, package-scoped launch context through a versioned generic ABI. It contains validated portable values, approved runtime paths, and the launch mode. ABI v1 reference packages keep their current entry point and behavior. Metadata checks and settings UI run without loading package code.
- **FR-005.** The external adapter owns all Valve integration, including App ID rules, DLL and interface names, Steam initialization, callbacks, achievement state and shutdown. It provides the typed API `isAvailable()`, `unlockAchievement(name)` and `achievementStatus(name)`, with statuses `idle`, `pending`, `confirmed`, `unavailable` and `failed`. A successful callback and the expected App ID establish confirmation.
- **FR-006.** Portable Windows export stages enabled packages using only the generic dependency inventory. The output contains the approved adapter and matching redistributable when enabled. Developer source paths, machine approval data, and development launch files stay outside the export. Steam supplies the release launch context.
- **FR-007.** Remove the preview-specific Swift runtime bridge, AdaScript global, settings, package intake and launch/export handling from the Ada PR. There are no preview users to migrate. The new host supports the standalone extension ZIP and its explicitly imported API.
- **FR-008.** Keep Steam-specific implementation, manifest, localized labels, examples, SDK guidance, tests and packaging source in AdaEngine/Steamworks. The Ada repository keeps the generic host, guides and reference packages. A generic docs link may refer to the external package.

## AdaEngine Design

### Repository boundary

| Owner | Responsibilities |
| --- | --- |
| **AdaEngine/Ada** | ZIP and manifest validation, package settings UI, local content approval, generic namespaced imports, runtime ABI, loading, lifecycle, diagnostics and portable export |
| **AdaEngine/Steamworks** | Package metadata, SDK selection requirements, App ID labels and values, Steam-specific validation and launch behavior, adapter, public API, package build, release and setup documentation |

No compiled Ada target links Valve libraries, registers a built-in Steamworks global, or branches on a Steam-specific package ID, file name, SDK layout or App ID. A compatible user can update the adapter ZIP independently of the Studio or player binary.

### Settings, dependencies and launch

- The initial generic settings scope covers bounded integer project values and developer-selected dependency files. A package can describe a safe, fixed relative path under a selected folder. The host renders text and supported field types using existing Studio controls. Package metadata supplies labels, help text and dependency names in English and Russian. Arbitrary UI scripts, editor-process DLLs, dependency downloads, machine-wide search and implicit environment imports are outside this scope.
- For installation and approval, validate portable setting constraints and the file layout, target architecture, dependency declarations and approved bytes. Keep relative package paths deterministic. Reject path traversal, links that escape the selection, and conflicting dependencies. Leave SDK interface compatibility and vendor-specific failures to the adapter in the game process.
- Keep the existing Native Extensions list and approval components. Packages with settings get a **Configureâ€¦** action using the shared 12 pt button role. Save commits validated values; cancelled edits and an unsuccessful selection preserve the previous choices. The review dialog shows the resolved dependency names. See the [rendered Windows proposal](separation-settings-proposal.png).
- Add an optional versioned runtime-context entry point for packages that need settings. Existing v1 bindings and packages continue to work. A launch uses one immutable snapshot for settings, package files and dependencies, including through script reload.
- The player gives Window Play a private working directory when a package requires one. The adapter owns creation of the Steam development App ID hint under that directory. The host owns the directory lifetime and cleanup. The adapter only uses this hint in the explicit developer mode. In exported games it uses the Steam client's context and compares the reported App ID with the configured project value. [Valve Steamworks API overview](https://partner.steamgames.com/doc/sdk/api#initialization_and_shutdown)
- The package's public API keeps the existing import and method signatures. A project can add `import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";` to preserve the names used at gameplay call sites.

### Preview retirement

The approved revision supersedes the requirement to provide a preview runtime or migration in the new host. The earlier preview has no users. The new host supports the native extension and its explicitly imported API. Existing public GitHub release history remains available.

### Documentation

- Update [StudioNativeRuntimeExtensions.md](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioNativeRuntimeExtensions.md) with the generic install, configuration, approval and export workflow. Retain its DocC Topics and offline catalog links. Link to the public external Steamworks guide from the documented plugin examples.
- Author Steamworks setup and the runnable achievement example in AdaEngine/Steamworks. Link the guide from its README and Store listing. Verify the AdaScript example against the released metadata and regenerate and check the Studio offline catalog.

## Success Criteria

- A frozen Studio/player build runs two independently built extensions with the same generic configuration and dependency flow. Neither the engine source nor its compiled targets contain a Steamworks integration or a Steam-specific branch. The engine builds without the Steamworks source checkout or Valve SDK.
- The Steamworks ZIP is built in the external repository using the published extension contract. The archive contains the adapter, metadata and user materials. A compatible player acquires the API only when the package is installed and enabled.
- Both Window Play and a relocated Windows export report the fixture result. The public release also confirms a configured achievement using an authorized Steam test app, and runs on a test machine without a developer SDK.
- Copied, repointed and updated packages demonstrate local approval, dependency pinning, and rollback. Generic fixture code remains inactive during installation, settings, approval and static analysis. The exported tree contains no development launch files.
- Evaluate the Windows settings and review states with keyboard navigation, English and Russian labels, narrow width, and consistent control typography. Verify the discoverable guide and its sample before release.

## Assumptions

- The scope remains Windows x64 AdaScript Window Play and portable Windows export. Other platforms, Steam features beyond achievements, and general-purpose Studio add-on code are outside this release.
- The public release still requires a publisher-authorized Steam test app, a published test achievement, an entitled account and a private test depot or branch. No authorized test app is currently available.
