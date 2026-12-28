# Feature Specification: Steamworks native extension

- **Work item** `079-steamworks-native-extension`
- **Classification** Improvement
- **Status** Draft for approval
- **Created** 2026-12-28

Game developers can download Steamworks from Ada Asset Store, install it in a Windows x64 AdaScript project, and award Steam achievements. The game loads the Steamworks adapter as a native extension so future adapter releases can use the supported extension ABI with an existing compatible player.

## User Scenarios & Testing

### User Story 1 — Download and configure Steamworks (P1)

A developer opens **Ada Asset Store → Tools → Steamworks**, downloads the ZIP, and imports it into an open project. Studio shows Steamworks under **Project Settings → Native Extensions** with approval required. The developer enters the game's App ID, selects the local Valve SDK in the Steamworks settings, reviews the package, and enables it for that project.

**Independent test.** Download the published ZIP in a clean browser session and install it on Windows. Complete setup, close and reopen the project, and verify that a copy of the project needs its own local approval. Verify the same ZIP also works through the Store's **Install local plugin ZIP** command.

### User Story 2 — Award an achievement from gameplay (P1)

A developer imports the package's Steamworks API and calls it when a gameplay goal is met. Studio's Window Play shows whether Steam is available and whether the unlock was accepted. If the Steam client is closed or unavailable, gameplay can continue and the achievement calls report `unavailable`.

**Independent test.** Start Window Play with an entitled Steam account and a published achievement on an authorized test App ID. Trigger the sample's goal and see `confirmed` and the achievement in Steam. Test a launch with Steam closed and verify the same gameplay goal still completes.

### User Story 3 — Ship a Steam build and migrate a preview project (P1)

A developer with a legacy Steamworks preview project follows an explicit migration. The existing App ID and SDK selection are available for the native package, and the developer adds one import to each script that uses Steamworks. The exported Windows build awards achievements when Steam starts it on a Windows machine with no developer SDK.

**Independent test.** Open a project using the legacy preview ZIP. Verify the existing project runs before conversion, follow the migration walkthrough, and verify only one Steam session initializes. Launch the exported build through a private Steam depot or branch and confirm a configured achievement using an entitled account. Use a fresh achievement or test account so a prior unlock cannot satisfy the test.

### Edge Cases

- A malformed or incompatible ZIP, cancelled update, or interrupted install preserves the previous package and project settings.
- Missing, changed, or incompatible SDK bytes give a recovery message. Studio requires review of changed executable content before the next game launch or export.
- An unknown achievement or failure from Steam yields a gameplay status. Positive confirmation follows Steam's successful result.
- Mixed legacy and native activation gives one diagnostic with a migration action. Opening an existing project does not rewrite its scripts or activate a new package.
- A disabled package contributes no native code or extension API to the build. A non-Steam build can select its own gameplay sources through the existing project build-file selection.

## Requirements

### Functional Requirements

- **FR-001.** Publish the free Steamworks 1.0 release with package version `1.0.0` in the Ada Asset Store Tools category. The listing gives the compatible Studio version, Windows x64 scope, license, local SDK prerequisite, and instructions. An unauthenticated visitor can download the verified release artifact.
- **FR-002.** The Store and Native Extensions local ZIP flows recognize the native package, install into the selected project, and start with its execution disabled. Activation and update require the native extension content approval for the particular project and computer.
- **FR-003.** Keep the game App ID in the project configuration and the selected SDK path local to the developer. The public ZIP and source repository contain the Ada adapter, its API metadata, and author materials. Valve SDK files, account credentials and developer-only launch details stay outside those public artifacts.
- **FR-004.** On Windows, the game process loads Steamworks via the native extension system. It drives Steam callbacks during gameplay and shuts down the one Steam session cleanly. The same extension handles Window Play, script reload and exported Windows gameplay.
- **FR-005.** The typed AdaScript API exposes availability, an idempotent unlock request by API name, and a status query with `idle`, `pending`, `confirmed`, `unavailable`, and `failed`. Steam initialization failure on an otherwise valid build leaves gameplay available.
- **FR-006.** A Steam-enabled export carries the pinned approved adapter and the matching developer-supplied Valve redistributable. Steam supplies the launch context for the release. A failed export preserves an existing runnable output.
- **FR-007.** Projects on the legacy preview keep their working path until they choose the native package. The migration reuses setup, documents the import change, and prevents two Steam sessions in one game process.

### Key Entities

- **Store release** — public version, compatible Studio range, license, and ZIP.
- **Project configuration** — installed extension, App ID, and authoring-machine SDK selection.
- **Approved payload** — exact adapter and SDK binary bytes selected for the project.
- **Steam session** — current availability and outcomes for requested achievements.

## Success Criteria

- A visitor can download the released ZIP anonymously, install it in one project and see it under Native Extensions. A second project remains unaffected.
- An approved package exposes the example methods and argument types to AdaScript tooling. Two versions of the adapter can use the same compatible player binary under the versioned ABI.
- Window Play and a Steam-launched export each confirm a configured test achievement. The export runs on a Windows system with no developer SDK installation. Closing Steam in the local test produces `unavailable` and still permits gameplay.
- Replacing executable bytes requires new approval. Invalid inputs preserve the previous project installation and Windows export. An existing preview project still launches and a converted project initializes one session.

## Assumptions

- The first native Steamworks release supports Windows x64 AdaScript, Window Play, and native Windows exports. Additional Steam features and platforms are outside this improvement.
- Feature 077 provides the native runtime extension host. The public release requires shipping the compatible Studio/player build.
- Use the AdaEngine-owned Steamworks repository, which has a [1.0.0 preview release](https://github.com/AdaEngine/Steamworks/releases/tag/v1.0.0). The current public Store catalog search found no Steamworks listing. Check the publisher's existing listings before creating a free public Tools listing.
- Live evidence needs a publisher-authorized Steam test App ID, a published test achievement, an entitled account, and a private test depot or branch. Tests using a fixture DLL cover local integration behavior and are supplemental evidence.

## AdaEngine Design

### Distribution and setup

- Release the Ada-owned adapter and reviewed package sources in [AdaEngine/Steamworks](https://github.com/AdaEngine/Steamworks) as package `adaengine.steamworks` version `1.0.0` using Git tag `native-v1.0.0`. The package ID, release tag, and native ZIP filename distinguish it from the preview with the same version number. The Store uses its Tools ZIP listing and download. Look up the native package format using its root manifest and route both local import commands to the existing native extension validator and project installation policy. Keep the existing download and settings controls. Reuse the approved [Steamworks settings](../075-steamworks-game-plugin/steamworks-settings-proposal.png) and [native extension review](../077-native-runtime-extensions/native-extension-proposal.png) visuals. Use existing Studio sizing and English and Russian text for setup and failure states.
- Reuse the supported local Valve SDK selection and existing App ID setting. Extend the native package validator to distinguish bundled files from a locally supplied runtime dependency. Bind the fixed `redistributable_bin/win64/steam_api64.dll` to this package through an explicit local dependency selection. Use the same binaries and approval fingerprint for developer launches and export. The Store archive declares the requirement. The validated project/game snapshot contains the resolved runtime bytes needed by the adapter. Keep the local absolute SDK path out of project files and export.
- Show version, package identity and SDK dependency in the execution review. Validate the Valve DLL architecture, supported Steamworks interfaces and fingerprint before enabling; a changed SDK or upgrade follows the same review. Decline an archive-specified external host path or download location. Keep a single owner of the pinned selection across startup and reload.

### Game API and lifecycle

- Use the versioned Windows x64 C ABI from feature 077. Move Steam initialization, callback delivery, achievement state and Steam shutdown into the adapter. The game process loads the compatible Valve binary by the checked absolute path from the launch snapshot or portable package. Reuse developer launch context for Window Play, with temporary `steam_appid.txt` owned by the launch session. Steam-launched exports use Steam's context and package the matching redistributable. [Steamworks API overview](https://partner.steamgames.com/doc/sdk/api)
- The package exports `SteamAchievements`. Projects can preserve their calls by using `import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";`. Publish typed `isAvailable() -> Bool`, `unlockAchievement(name: String) -> String`, and `achievementStatus(name: String) -> String`. The selected namespace keeps imported methods independent of the legacy global.
- Use Steam's achievement operations and result callbacks to distinguish queued work from confirmed storage. Report an actionable Steam initialization or callback failure in the appropriate runtime output. [Steamworks Stats and Achievements](https://partner.steamgames.com/doc/features/achievements) [ISteamUserStats](https://partner.steamgames.com/doc/api/ISteamUserStats)
- Preserve the legacy preview launcher for existing installations during migration. The developer selects which integration is active using the existing project controls. The launcher checks for simultaneous legacy and native activation before initializing either session.

### Documentation and acceptance

- Update the discoverable DocC [Steamworks achievements guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSteamworks.md) and its offline copy. Cross-link the native extension install guide when both features ship. Update the Store listing and the adapter repository README with the same download, migration and compatibility steps. Link the runnable achievement sample from the listing and the public package instructions.
- Verify the release archive and the static import, version/SDK approval, update rollback, one session per process and Windows export through targeted tests. Verify the sample in a staged Windows Studio build and the exact distributed ZIP through one Steam-launched export. Run localization, documentation catalog and contributor checks.
