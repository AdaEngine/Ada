# Ada Studio CLI for games and automation

Status — approved scope in the Codex conversation on 2026-12-01.

## Scope

Allow Ada Studio users to install releases, run and test games, drive an open workspace,
set up their AI clients, and manage projects from a terminal. Follow Unity CLI's command
discovery, grouped syntax, and explicit project targeting while using the services and
formats that own these operations in Studio.

Deliver this scope together. Account switching, delegated consumers, and analytics
reporting depend on their corresponding service contracts. Evaluate these dependencies
in the same implementation and verification effort as the other commands.

All phases support human-readable output and structured JSON where the command returns a
result. Commands that consume or produce a protocol or a standalone document describe their
stdout contract separately. Automation must receive an actionable error and a nonzero exit
when an operation cannot complete. Existing CLI entry points keep their scripts working,
including `project inspect`, `validate`, and Android export with deployment flags.

## Install a published Studio release

`adastudio install <tag>` installs an official GitHub Release. `adastudio install latest`
resolves the most recent published stable release with a supported distribution for the
host. The command reports the resolved tag and installed path. The default destination
includes the tag so users can install versions side by side, including while a different
version is open.

Publish a standalone `adastudio.exe` as a separate Windows x64 GitHub Release asset so a
first-time user can download it and run `adastudio install latest`. Installation runs
without an editor process, repository checkout, Python, or Swift toolchain. Running the
bundled `adastudio` from an existing Studio installation exposes the same command and
install behavior. `ada_tool.py` remains the contributor entry point for source builds and
development setup.

The public CLI resolves the official asset for the platform and architecture, downloads
it into staging, and verifies its published SHA-256 before extraction and installation.
Distributions include Windows x64 ZIPs, Linux x86_64 and aarch64 tarballs,
and notarized Mac ZIPs for Apple silicon, Intel or both. Publish a checksummed
portable installer per Linux CPU and one signed, notarized universal Mac installer.
The same executable handles installation from the corresponding bundled launcher.
For Linux and macOS, search stable releases across pages, prefer the native
archive, check the payload CPU and skip incompatible legacy universal candidates
for `latest`. Never fall back after a verification error. An exact tag can
select a published prerelease. See [the approved contract](../../specs/028-install-studio-releases/spec.md).
Publish from private staging with an exclusive rename to the tag directory
under Linux's XDG data home or a versioned app under `~/Applications`.
An optional
`--destination <directory>` selects another user path and applies the same destination
validation and recovery rules. A missing asset, missing checksum, or failed verification
returns a nonzero exit without writing destination files. An interrupted install leaves any
previous release usable. `--format json` reports the resolved release and installation
path for automation.

### Set up the CLI from Desktop Studio

Standalone Windows, macOS and Linux expose **Settings > General > Ada Studio CLI**.
A local, user-owned executable path takes precedence over automatic discovery in
the process and persistent user `PATH` locations. Users commit the path with
**Apply**, can clear it to restore discovery, and can explicitly run the selected
file's version check. The first workbench offers current-user installation when
the CLI is unavailable. The installer uses the bundled launcher when present
and directs users to the release installation guide otherwise. See the [accepted
CLI setup specification](../../specs/080-studio-cli-setup/spec.md) for notification
lifetime, validation and platform behavior.

## Command the open workspace

`adastudio status --format json` reports available Studio instances and their current
projects. `adastudio command` lists command groups. `adastudio command <group>` lists the
group's available operations and arguments. Invocation uses
`adastudio command <group> <operation> --project <directory>`, with the current working
directory as the default project lookup. A call requires exactly one matching, ready
instance. Discovery reports ambiguity without choosing a workspace.

| Group | Operations |
| --- | --- |
| `editor.playmode` | `start`, `stop`, `status`, `capture` |
| `editor.scene` | `list`, `get`, `apply`, `undo` |

The commands use the live workspace. For example, `adastudio command editor.playmode start
--project ./MyGame` starts local Play in the selected Editor. Stopping Play is scoped to
that session. `capture` returns the game camera's frame path. Scene reads include the current
revision. `editor.scene apply --path <scene> --revision <revision> --operations-file
<file>` submits the existing Ada scene operations as one batch. The current revision
check, undo behavior, and document validation apply to CLI edits. JSON responses use
stdout, diagnostics use stderr, and failures return a nonzero exit.

The desktop editor owns discovery and a local authenticated request interface for the
terminal client. CLI and AdaMCP share the existing operation handlers and main-actor
workspace state. The terminal request does not need an MCP client in the calling agent.
A shell-side MCP client is a smaller alternative, but a direct interface provides explicit
instance discovery and a stable shell contract independent of MCP sessions. Initial live
command validation targets macOS and Windows. The selected project must already be open.

### Project commands

The [AdaScript CLI commands specification](../../specs/010-adascript-cli-commands/spec.md)
extends the live bridge to saved annotated functions in the project's `Commands/`
source root. Group discovery shows the selected workspace's project commands.
An invocation from a subdirectory resolves the nearest Ada project. An explicit
`--project` selects the named root. Studio validates arguments before execution
and runs the function with the bounded editor scripting profile. Commands can
opt in to a detached live scene context and commit a single undoable batch.
The terminal keeps the same text, JSON and failure reporting.

## Run a game and run its tests

`adastudio run --target android [--project <directory>] [--device <serial> | --emulator
<name>]` installs and launches an existing APK for the project. It uses the latest
successful matching export recorded in the existing output or the artifact selected by
`--artifact <apk>`. If no usable APK is available, the command prints how to export one.
The deployment uses the same Android device selection, emulator startup, installation, and
launch services as Studio. If more than one device qualifies, request an explicit device
or emulator. A successful export alone is not a successful run. The report states whether
the app launched and which artifact and device were used.

`adastudio test [--project <directory>] [--filter <name>] [--format json]` runs tests
without opening Studio. It dispatches AdaScript projects to the existing `@test` runner
and SwiftPM projects to `swift test`. The CLI waits for completion and returns a failing
exit status when tests fail, the test runner fails, or no test matches. Return test counts
and available structured failures. Use the same test selection and execution services from
the CLI, the Studio Test action, and AdaMCP. The existing editor task and log interfaces
continue to support interactive and asynchronous callers.

## Connect AI clients and manage skills

- `adastudio mcp [--project <directory>]` starts a stdio server for the selected open
  Studio workspace through AdaMCP. Stdout carries MCP messages and stderr carries
  diagnostics. CLI and MCP share workspace discovery. A pinned project cannot fall
  through to a different open project.
- `adastudio mcp configure <client>` writes or updates the Ada Studio MCP entry in the
  selected client. Include `--list` for supported clients, `--dry-run` for preview,
  and optional project pinning. Repeated configuration is idempotent and preserves
  unrelated client entries and settings.
- `adastudio setup <client>` configures access to Studio and installs the Ada skill
  bundle where the chosen client supports skills. Codex and Claude Code are the initial
  adapters. The requested client set also includes Antigravity, GitHub Copilot, Grok,
  OpenCode, Qwen, and VS Code. `setup all` uses installed, supported clients and reports
  an outcome for each client. It shares the same adapters as `mcp configure` and
  `skill install`.
- `adastudio skill list|show|install|refresh|sync|disable|enable|uninstall` uses the
  Studio skill catalog as the source for shipped skills. `list` and `show` work offline.
  `install` copies the selected skill or bundle to the selected client. `refresh`
  updates selected managed installs and `sync` reconciles all managed installs for the
  client with the current bundle. Enable, disable, and uninstall apply only to copies
  managed by the CLI. Keep user-owned copies and local edits intact by default, and report
  conflicts with the exact skill and client.

## Read and cache documentation

`adastudio docs [<article-id>]` reads a bundled article by ID or presents a searchable
index when no ID is supplied. Include `docs search <query>` and `docs toc` for navigation.
Reuse the catalog used by Studio and its offline agent tools. Explicitly versioned
documentation snapshots can be listed with `docs cache`, downloaded with
`docs cache add <version>`, and removed with `docs cache clear [<version>]`. Cache
operations touch only downloaded snapshots. Reading the bundled documentation works
offline, including after clearing the cache. Add downloaded snapshots when the release
pipeline publishes a matching versioned catalog.

## Manage assets, projects, and Studio Tool plugins

- `adastudio store download <uuid> --output <path>` saves a bounded public ZIP to
  a new path and reports length and SHA-256. It never installs or executes content.
- `store mine`, `store publish --manifest <file>` and `store update <uuid> --manifest <file>`
  use the selected Ada Cloud account. Writes require `--confirm-rights`. Use
  `--dry-run` instead for offline input validation. Omitted update fields are
  retained. A replacement archive requires a version change. Check the listing
  after an uncertain result before retrying. Authentication is restricted to the
  configured environment. Storage tickets never receive account credentials.
- Linux desktop login uses the existing PKCE exchange, an xdg callback and
  Secret Service via secret-tool. Missing secure storage cannot cause a plaintext fallback.


- `adastudio assets inspect|export|import` works with a versioned Ada asset bundle.
  Inspect shows the manifest and dependency list without modifying the project. Export
  packages selected assets and supported dependencies. Import validates entries and
  dependencies, previews collisions, and fails before writing when a collision is
  unresolved. Use the appropriate Studio importer for supported assets. Document the
  bundle format separately from full project archives.
- `adastudio projects list|add|remove|create|open|close|info|verify|pin|unpin` uses
  Studio's project registry and templates. Adding registers an existing project,
  removing unregisters it, and closing an open project follows the editor's unsaved
  changes behavior. `projects info` and `projects verify` use the same services as
  the current inspection and validation commands.
- `adastudio projects clone|link|unlink|require|report|size|audit|upgrade|clean|export|import|exec`
  covers additional project workflows. Define `link cloud` and
  `link vcs` with their corresponding `unlink` operations. Report and audit summarize
  registered project or workspace state. Require checks or installs the project's
  required Studio version, size reports project disk usage, upgrade applies supported
  migrations, and clean previews and removes generated outputs. Export and import use
  a portable project archive. Exec runs an explicitly supplied executable and argument
  list in the selected project directory.
- `adastudio plugin list|install|changelog|upgrade|remove` manages project-local Studio
  Tool packages. Use the existing ZIP validator and plugin installer. Start with a
  local ZIP for installation and an explicit newer archive for upgrade. Show published
  changelogs and support install or upgrade by ID and version when the Ada Asset Store
  exposes matching package metadata. Installed code needs the existing project grants
  before activation.

## Sign in to Ada Cloud and control analytics

`adastudio auth login|status|logout` uses the Ada Cloud browser sign-in flow and
platform credential storage shared with Studio. The terminal reports account and server
status without exposing credentials. `auth accounts|switch|default` extends the
single-session model to multiple saved accounts. Switching updates the active account
for subsequent Studio and CLI operations. `auth consumers|revoke` and
`auth broker ensure` require delegated sessions and a defined local broker contract. Revocation
success requires confirmation from the owning local or remote service.

`adastudio analytics status|opt-in|opt-out` reads and writes a per-user usage analytics
preference shared with Studio. Usage analytics starts disabled. Opt-out stops subsequent
usage reporting immediately. Status distinguishes consent from reporting availability.
Events, their permitted fields, and the reporting destination must be documented before
reporting is enabled. Keep project contents, user paths, command arguments, credentials,
and agent inputs outside analytics event payloads.

## Acceptance and documentation

- Run the separate Windows x64 CLI release asset in a clean environment with Studio,
  the source checkout, Python, and Swift absent. Install a release using the latest selector,
  check the distribution can launch, and install a second release by exact tag through the
  bundled CLI. Verify coexistence and that a missing asset or invalid checksum leaves an
  existing installation usable.
- Open a fixture project on macOS and Windows. Discover the correct Studio instance,
  start Play from the terminal, capture a game frame, stop Play, and check its final status.
- Read a scene from the terminal, apply a batch at the returned revision, and undo the
  edit in the same workspace. Reject a stale revision and ambiguous instance selection.
- Exercise the same scene operation through AdaMCP and the terminal to check consistent
  validation and state changes. Verify stable JSON results and exit statuses for scripts.
- Run a completed Android export on a selected device or emulator and verify that the
  application starts without rebuilding it. Run the same passing and failing AdaScript
  and SwiftPM fixtures through the CLI and the Studio or MCP paths, with a matching
  filter and a no-match filter.
- Complete a stdio MCP handshake and invoke a tool against the pinned project. Configure
  each supported client twice using an isolated fixture that contains unrelated settings.
  Verify that setup, refresh, sync, enable, disable, and uninstall preserve user-owned
  skills. Open a bundled article and read the table of contents with networking disabled.
- Round-trip a project archive and an asset bundle. Reject a conflicting import without
  partial writes. Create and validate a project from a supported template and verify
  that unregistering it preserves its files. Install and upgrade a plugin through the
  same package checks and activation rules used by Studio.
- Exercise Ada Cloud login, status, and logout against the shared credential store.
  Cover account switching and revocation when their services ship. Observe the actual
  analytics sender without consent, after opt-in, and after opt-out. Verify the default
  and opt-out prevent usage events.
- Update `Editor/Documentation/CLI.md` and its navigation in `README.md` for game
  developers and automation authors. Document the commands as they ship, including the
  platform and client requirements. Link relevant existing Android, build, and Studio Tool
  guides. Run the documented examples against the production entry points, check the guide
  links, and run the offline documentation check for affected guide sources.
