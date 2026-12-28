# Steamworks game plugin for Ada Asset Store

**075-steamworks-game-plugin** · Feature · Draft · 2026-12-28

An Ada Studio developer can download an optional Steamworks plugin from Ada Asset
Store, add it to an existing game, and call Steamworks from gameplay. The first
release covers Windows x64 AdaScript games in Window Play and native Windows exports.

## User Scenarios & Testing

### Install Steamworks in a game (P1)

A developer finds **Steamworks** under **Tools** in Ada Asset Store, downloads the
ZIP, and installs it into an open project using **Install local plugin ZIP**. In
project settings, the developer enables Steamworks, enters the game's Steam App ID,
and selects their local copy of Valve's SDK. A second project remains unaffected.

**Independent test.** Download the published ZIP in a clean browser session, import
it on Windows, configure the project, and reopen it. Confirm the settings remain
available and the plugin is absent in a second project.

### Use an achievement during gameplay (P1)

A developer starts Window Play with Steam running and an account entitled to the
configured game. AdaScript can read Steamworks availability, request an achievement
unlock, and observe whether Steam confirmed it. The example grants a configured
achievement when the player completes a goal. On a launch without Steam, the same
game runs and can use the unavailable status to skip Steam-only actions.

**Independent test.** Use a Steam partner test application with a published achievement.
Run the example, complete its goal, and check the result in Steam. Relaunch with Steam
closed and verify that the same goal still completes in the game.

### Export a Steam build (P1)

A developer exports a native Windows game with Steamworks enabled. The packaged game
uses the configured integration when launched from the corresponding Steam depot on
a Windows PC that has a Steam client and no developer SDK. The developer can also
disable Steamworks for a non-Steam build of the same project.

**Independent test.** Launch an exported game from a private Steam test branch on a
machine without the SDK and confirm an achievement. Export with the integration
disabled and verify that the resulting game starts with Steam closed.

### Edge cases

- An invalid, incompatible, cancelled, or interrupted install leaves any prior working
  installation intact. Updating preserves the project's App ID and SDK selection.
- Studio identifies missing SDK files, an unsupported SDK version, a wrong architecture,
  an invalid App ID, and a Steam initialization failure with a reason and a recovery step.
  A Steam-enabled export with invalid setup stops before replacing an existing output.
- Unavailable Steam and a rejected or timed-out achievement request are observable from
  AdaScript. Local gameplay remains usable and a later launch can retry initialization.
- Disabling or uninstalling applies to the next Play or export and withdraws access for
  that project. An already-running game keeps the configuration it was launched with.
- An explicit Steam-enabled export to an unsupported target produces a diagnostic.
  A game with Steamworks disabled can still run on its existing targets.

## Requirements

### Functional requirements

- **FR-001.** Publish a versioned, freely downloadable Steamworks ZIP in the Ada Asset
  Store Tools category. The listing identifies the Windows x64 AdaScript scope, SDK
  prerequisites, package license, and install guide.
- **FR-002.** Install and update the addon through the existing project ZIP import flow.
  Installation and enablement are separate user actions. Studio validates the package
  before replacing an installation and provides project-scoped disable and uninstall.
- **FR-003.** Store the opt-in and Steam App ID in the project configuration. Keep the
  selected SDK path local to the developer's machine. The package and source control
  contain no Steam credentials or Valve SDK files.
- **FR-004.** Initialize Steamworks in the game process on Windows x64, deliver callbacks
  during the game loop, and shut it down when the game exits. Both Window Play and the
  exported player use the same gameplay-facing contract. Repeated Play/Stop and script
  hot reload preserve correct ownership of the Steam session.
- **FR-005.** AdaScript can read availability and request an achievement unlock by its
  Steamworks API name. Gameplay can distinguish pending, confirmed, unavailable, and
  failed outcomes. Positive confirmation follows Steam's result for persisted state.
- **FR-006.** An enabled Windows export validates the configured SDK and includes the
  required redistributable from that SDK. A release build launched through Steam uses
  the launch context supplied by Steam. Temporary developer launch data stays local.
- **FR-007.** Disabled, missing, or unsupported Steamworks returns a stable unavailable
  status from gameplay. Disabled builds omit the Steam library. Existing projects keep
  their current behavior unless their developer enables the plugin.

### Key entities

- **Store release** — signed-in publisher's listing and versioned, downloadable addon.
- **Project installation** — installed addon version and its project-scoped enablement.
- **Steamworks configuration** — game's App ID and machine-local SDK selection.
- **Game Steam session** — current availability and outcomes of achievement requests.

## Success Criteria

- **SC-001.** A user can download the public listing's ZIP, install it in one existing
  project, configure it, and verify isolation from a second project in one walkthrough.
- **SC-002.** A golden-path run from Studio and one Steam-launched export each confirm a
  configured test achievement. The export is tested without an installed developer SDK.
- **SC-003.** With Steam closed or the plugin disabled, the same example completes its
  gameplay goal, reports Steamworks unavailable, and stays responsive.
- **SC-004.** A failed update preserves the previous installation. A Steam-enabled export
  with invalid setup preserves the prior export and identifies what to fix.

## Assumptions

- The first game integration targets AdaScript on Windows x64. macOS, Linux, mobile,
  Web, SwiftPM projects and in-editor scene previews are outside this release.
- Achievements are the first Steam feature exposed to gameplay. Matchmaking, Steam Cloud,
  DLC, overlay controls, DRM, and the general-purpose Steamworks API are outside v1.
- Developers obtain the supported SDK release from Valve. The live acceptance test
  needs an authorized Steam partner App ID, a test depot, and a configured achievement.
  [Steamworks SDK](https://partner.steamgames.com/doc/sdk)
- The listing uses a Store account authorized to publish the Ada-authored addon and
  the existing permissions for the publisher's Store and Steam test accounts.

## AdaEngine Design

### Package, runtime, and ownership

- Reuse the Store's **Tools** addon listing and ZIP download. Extend the existing
  addon validator with a versioned, declarative Steamworks addon description and route
  it to project runtime installation. Current Studio Tools addons continue through
  their existing editor-tool activation path. The Steamworks ZIP contains the addon
  descriptor, license, setup instructions, and an example. The example is opt-in.
  The ZIP can select Ada's known Steamworks integration. ZIP content supplies no native
  code, archive-specified library path, build command, or arbitrary runtime registration.
  [Current Studio Tools package contract](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioTools.md)
- The game runtime owns the Steamworks adapter. The editor owns validated installation,
  project settings, and export staging. Windows Window Play uses its game child process
  for initialization, callback delivery, and shutdown. Load the Valve library only
  from the explicitly configured SDK or staged game files and validate compatibility
  before use. The AdaScript-facing capability follows the resolved runtime and provides
  an unavailable response outside an enabled game session.
  [Windows Play design](../034-isolate-windows-play/spec.md)
- Use Valve's client lifecycle, callback dispatch and achievement persistence semantics.
  Support one documented SDK version or version range and verify the actual loaded
  interface. Only the game export stages the developer-provided runtime DLL for release.
  Keep the developer App ID file out of release artifacts. Scope initialization failure
  diagnostics to the launch and avoid logging player identifiers or secrets.
  [Steamworks API lifecycle](https://partner.steamgames.com/doc/sdk/api) ·
  [Steam achievements guide](https://partner.steamgames.com/doc/features/achievements)
- The existing ZIP import and an explicit project opt-in fit the requested download flow.
  An editor-only tool would leave exported games without the integration. A generic
  loader for native code downloaded from the Store would broaden the trust boundary.

### Studio settings proposal

Reuse the existing Store download, project ZIP picker, and settings save action.
Show a Steamworks section in Project Settings → Runtime after installation. Keep the
App ID and SDK selection visible in setup and ready states. Use the existing toggle,
field and folder picker with localized status text. Save commits project settings.
The status names the missing input or confirms the SDK files are ready for a Windows run.
The game reports its live Steam connection during Play through Output and AdaScript.
The proposal uses the existing runtime settings layout and Studio theme.

![Steamworks settings with setup required and ready states](steamworks-settings-proposal.png)

### Release evidence and documentation

- Verify the actual Store listing and download using a clean browser session. Install
  that release ZIP in Studio. Validate update, disablement, uninstall, wrong or missing
  SDK, Steam unavailable, two projects, repeated Windows Play, a standalone clean
  export, and a privately staged Steam release. Use local substitutes for repeatable
  error tests and a real Steam account for the release acceptance result.
- Author `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSteamworks.md` for game
  developers. Link it from the AdaEngine DocC Topics, Studio Tools and Build & Export,
  add it to the Studio offline catalog, and link it from the Store listing. Include
  the public ZIP install, supported SDK setup, minimum AdaScript example, offline
  fallback, and Steam export. Run DocC and offline catalog checks and exercise the
  documented example along both game launch paths.
