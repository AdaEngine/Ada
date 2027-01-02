# Ada Studio CLI

Install Ada Studio, validate projects, run tests and automate the editor from a terminal.

The standalone macOS application includes `Contents/MacOS/adastudio`; the Windows
distribution includes a console `adastudio.exe` beside `AdaEditor.exe`. Linux
includes an `adastudio` launcher beside `ada-studio`. Each launcher forwards to
the installed editor. CLI dispatch happens before `AppRuntime` starts
and uses the editor's project validator, AdaScript builder and native exporter.
No window, recent-project update or agent connection is required. The iOS entry
point, embedded runtime and mobile agent tools retain their existing behavior;
CLI implementation and SDK staging are available on macOS, Linux and Windows.

## Install Ada Studio with Windows Setup

Download and run `AdaStudio-Setup-<version>-windows-x86_64.exe` from the
[Ada Studio releases](https://github.com/AdaEngine/Ada/releases). The executable
contains the full distribution and works offline for your Windows account.
Choose an installation folder, then select **Install** and **Open Studio**.
You can also open Ada Studio from the Start menu afterward.

To update an existing copy, run the new Setup and choose **Update**. If Studio
is still running from that folder, save your work, close every instance, and
select **Check again**. Setup checks again immediately before replacing your
installation. If Setup retains a folder containing previous files, the
completion screen shows its location.

For portable use, extract the Windows ZIP and open `AdaEditor.exe` from the
extracted folder. To install from the terminal, see
[Install a Studio release](#Install-a-Studio-release).

## Install the command and open projects

When a project opens in standalone Studio and Studio cannot find `adastudio`,
the editor shows a setup notification. Choose **Install…** to add the bundled
command for your user account. If the launcher is missing from Studio, this
action opens [the release installation instructions](#Install-a-Studio-release).
You can also choose **Install adastudio Command in PATH…** from the application
menu (Ada Studio on macOS, Studio on Linux and Windows).

Open a new terminal after installation. Check the command's version, then open
a project from its folder:

```sh
adastudio --version --format json
adastudio .
adastudio "../My Game"
adastudio -- ./build
```

A directory argument opens the existing project in a new Studio window and
returns to the terminal. Relative paths resolve against the terminal's current
directory. Use `--` or `./` for directory names that match a CLI command.
Invalid projects report an error before launching a window.

Installation needs no administrator rights. macOS/Linux install a launcher in
`~/.local/bin` and add that directory to bash, zsh and fish startup files,
preserving existing settings. Windows adds the distribution folder to the current
user's persistent PATH. Repeating installation does not duplicate PATH entries;
an unrelated `~/.local/bin/adastudio` is never overwritten. Keep the installed
Studio folder in place; repeat installation after moving it. This menu action is
unavailable in App Store and mobile editions.

## Use a CLI you already have

Choose **Set path…** in the notification, or open **Settings > General > Ada Studio CLI**.
Enter the full path to `adastudio` (`adastudio.exe` on Windows), then choose **Apply**.
Use **Browse…** on Windows or macOS to pick the executable. For example, on Windows
enter `D:\Tools\Ada Studio\adastudio.exe`. Choose **Check CLI** to see the version
reported by the saved executable.

The path applies to all of your projects on this computer. If you move or remove
the executable, update the path in Settings. To use the command that Studio
discovers on its own, clear the field and choose **Apply**. The Settings path is
used inside Studio. To run the command by name in a terminal, install it in `PATH`.

Linux supports help/version, `project inspect`, `validate`, `doctor` and
`agent-resources`. CLI app export is unavailable on Linux; use the Studio
workbench for local Build/Run.

```powershell
.\adastudio.exe --help
.\adastudio.exe --version --format json
.\adastudio.exe project inspect --project 'D:\Games\My Game' --format json
.\adastudio.exe validate --project 'D:\Games\My Game' --format json
```

Windows `inspect`, `validate`, help/version and `agent-resources` run without
opening a window or initializing a graphics adapter. Validation needs no external
Swift compiler. `doctor` checks the bundled SDK and host Swift; Web/Android
export uses the configured WSL worker and destination toolchains. A standalone
Windows game executable is not an export target yet; macOS app packaging requires
macOS. Unsupported targets return a structured environment diagnostic rather
than invoking macOS tools on Windows. `AdaEditor.exe --ada-studio-cli <command>`
also dispatches to the CLI; `adastudio.exe` preserves ordinary console wait,
stdout/stderr and Ctrl+C behavior.

```bash
STUDIO="/Applications/Ada Studio.app/Contents/MacOS/adastudio"
"$STUDIO" --help
"$STUDIO" --version --format json
"$STUDIO" doctor --format json
"$STUDIO" project inspect --project ./MyGame --format json
"$STUDIO" validate --project ./MyGame --format json
"$STUDIO" build --project ./MyGame --target macos --configuration release \
  --output ./Build/MyGame --format json
"$STUDIO" export --project ./MyGame --target web --swift /path/to/swift \
  --swift-sdk swift-6.3.2-RELEASE_wasm --output ./Build/Web --format json
```

Source development uses `swift run --package-path Editor AdaEditor
--ada-studio-cli <command>`. `ADAENGINE_GRAVITY_PACKAGE_PATH` selects the local
AdaScript compiler checkout. Installed Studio resolves its SDK from its own
bundle and never falls back to the developer's checkout. `--sdk` or
`ADA_STUDIO_SDK` explicitly selects another SDK.

## Commands and scope

- `project inspect`: decode, migrate in memory and validate metadata/layout;
  return the resolved project without rewriting metadata.
- `validate`: read saved AdaScript, enforce the project's type-checking mode,
  check the entry scene and validate runtime bindings through the existing
  builder. This does not import every asset, execute gameplay or compile Swift.
  SwiftPM projects receive metadata/layout validation only; the JSON report
  states `validationScope` explicitly.
  Style warnings are included by default. Add `--lint strict` to return exit
  code 3 for style violations in authored sources and tests, or `--lint off` to
  skip those checks. See [AdaScriptLint.md](doc:StudioAdaScriptLint) for the rules.
- `doctor`: locate the build SDK, Swift, Clang and Python 3. Web builds additionally
  need a matching installed Swift WebAssembly SDK.
- `build`: build and package an AdaScript macOS `.app`.
- `export`: package a macOS app on a Mac, or target Web or Android with the
  corresponding toolchain. Windows uses WSL for Web and Android exports.
- `run --target android`: install a built APK and check startup on a device or emulator.
- `test`: run AdaScript tests or the project's SwiftPM tests without opening Studio.

See <doc:StudioBuildExport> for supported project types and target requirements.
On iPad and iPhone, validation and Play use the embedded mobile services.

## SDK and distribution

Standalone macOS stages the CLI and `Contents/Resources/BuildSDK`; the Windows
release packager stages the console executable and adjacent `BuildSDK`.
The SDK contains the engine/compiler sources, resources, manifests, licenses
and a prebuilt AdaScript compiler. External Swift/Xcode tools and Python 3 are
required; SwiftPM may need network access to resolve package dependencies.
This is a source SDK, not a precompiled player template.

`scripts/stage-build-sdk.py` builds a missing compiler in the staged copy, never
inside the original checkout. The website signing lane signs the compiler and
CLI before the outer application. The CLI reads distribution metadata from its
containing app; a missing/unknown channel remains restricted. App Store and
mobile wrappers do not include this CLI or SDK.

## Automation contract

`--format json` writes one JSON report to stdout. Tool output goes to stderr.
Reports include `schemaVersion`, `cliVersion`, `command`, `ok`, `exitCode`,
`diagnostics`, `artifacts`, `details`, and optionally `project`. Diagnostics
include `code`, `severity`, `message`, and compiler-provided `file`, one-based
`line` and one-based UTF-16 `column`. Human messages may change; integrations
should use codes and fields. Syntax/runtime failures without structured source
locations have a message and code only.

Exit codes: `0` success, `2` invalid command/options, `3` invalid project,
`4` missing environment/toolchain or busy build, `5` failed native build/export,
`130` cancelled.

Unknown, repeated and missing options are rejected. Relative `--project`, SDK,
output and scratch paths resolve from the calling shell's working directory.
The default output is `<project>/Exports/macOS` (or `Web` / `Android`); default caches are
under `<project>/.ada/cli-build`. Project, output and scratch locks prevent
concurrent CLI writers. Locks release on process exit. The native exporter
stages output and retains the previous valid export when a build fails.

## Install a Studio release

Install the complete desktop application and its bundled engine SDK from
[AdaEngine releases](https://github.com/AdaEngine/Ada/releases). You can use
a newer installer to get an older release. Keep the installer for future
downloads since older bundled CLIs, including v1.1.0 on Linux and macOS,
do not have this command. A standalone installer needs no Go, Swift, Python,
source checkout or administrator access. The installed app still needs its
normal platform runtime dependencies. Check <doc:EngineLinux> for Linux packages
and <doc:StudioBuildExport> for the tools required to build games.

### Linux and macOS

From a release that lists the installer under **Assets**, download the file
for your machine and its adjacent `.sha256` file into a new directory.
Check the digest there before running the installer. Stop if the check fails.
For Linux ARM64 replace `x86_64` with `aarch64` in both filenames.
The installer and the Studio archive can come from different releases.
If the release you want has a matching Studio archive and checksum, you can
install it by exact tag using a newer installer. If no installer is available
for your machine, use the matching archive on the [download page](https://adaengine.org/download/).

```sh
# Linux x86_64
sha256sum -c adastudio-linux-x86_64.sha256 &&
  chmod +x adastudio-linux-x86_64 &&
  ./adastudio-linux-x86_64 install latest --format json
```

```sh
# macOS, Apple silicon or Intel
shasum -a 256 -c adastudio-macos-universal.sha256 &&
  chmod +x adastudio-macos-universal &&
  ./adastudio-macos-universal install latest --format json
```

The portable file only installs releases. You can rename it to `adastudio`
in that directory, or use the full CLI from a release that includes the
installer. For example, on Linux x86_64 or Apple silicon, choose the
corresponding command to install an exact tag in a fresh location.

```sh
# Linux
./adastudio install v1.1.0 --destination "$HOME/Apps/Ada Studio 1.1" --format json
CLI="$HOME/Apps/Ada Studio 1.1/adastudio"

# macOS
./adastudio install v1.1.0 --destination "$HOME/Apps/Ada Studio 1.1.app" --format json
CLI="$HOME/Apps/Ada Studio 1.1.app/Contents/MacOS/adastudio"
```

Run the installed CLI, replacing the project path with your own.

```sh
"$CLI" --version --format json
"$CLI" validate --project "./My Game" --format json
```

Without `--destination`, Linux uses `$XDG_DATA_HOME/ada-studio/releases/<tag>`
(default data directory `~/.local/share`) and macOS uses
`~/Applications/Ada Studio <tag>.app`. The destination is the final path,
relative to your current directory or absolute. It must be unused and must
end in `.app` on macOS. You can keep other installations open. PATH is unchanged.

`latest` looks for the newest stable release with a compatible archive and
SHA-256 file. An exact tag can also name a prerelease. If a tag lacks a
matching build, choose another tag or use `latest`. For example, the Mac
build in v1.1.0 requires Apple silicon. The older `editor-v1.0.0-20261013`
has a universal editor but an ARM-only AdaScript compiler, so it also requires
Apple silicon. The installer checks the downloaded
archive, CPU and package contents. macOS also checks signing and notarization.
A failed integrity check stops installation.

For automation, `--format json` prints one object. The tag identifies the
release independently of the bundled CLI's version.

```json
{"ok":true,"command":"install","tag":"v1.1.0","installedPath":"/home/ada/Apps/Ada Studio 1.1"}
```

Failures include `ok: false`, `command` and `error`. Exit codes are 0 for
success, 2 for usage errors, 4 for installation errors and 130 for cancellation.

### Windows x64

Download the portable `adastudio.exe` from the Assets section of an
[Ada Studio release](https://github.com/AdaEngine/Ada/releases) that publishes
the Windows distribution. From that directory run:

```powershell
.\adastudio.exe install latest --format json
.\adastudio.exe install <release-tag> --destination 'D:\Apps\Ada Studio'
```

The installed launcher also accepts `install`. Each release uses a separate
directory by default. Installation checks the published SHA-256 before
extracting. The JSON result includes the installed path. Open that directory
to launch Studio or use its `adastudio.exe` for subsequent commands.

## Run and test a game

```sh
adastudio run --target android --project ./MyGame --emulator AdaStudio_API35
adastudio test --project ./MyGame --filter movement --format json
```

Android run needs SDK platform-tools and Build-Tools. It installs and starts
the Ada-generated APK in the default Android export directory, or the one
selected with `--artifact <APK>`. Specify `--device <serial>` or
`--emulator <AVD>` when there is a choice. The command waits for the game's
startup markers. The test command runs saved AdaScript `@test` declarations
or uses the project's SwiftPM test runner. It reports failures and treats an
empty selection as an error.

## Drive an open Studio workspace

On macOS or Windows, open a project with an active scene. From the terminal:

```sh
adastudio status --format json
adastudio command editor.scene list --project ./MyGame --format json
adastudio command editor.playmode start --project ./MyGame
adastudio command editor.playmode capture --project ./MyGame
adastudio command editor.playmode stop --project ./MyGame
```

`adastudio command` lists command groups. `editor.scene get` returns the scene
revision. Pass that revision and a JSON array of operations in a local file
to `editor.scene apply --revision <revision> --operations-file <file>`.
Use `--path <scene>` when selecting an open document and
`editor.scene undo` to undo the active scene's latest operation.
Each Studio process advertises one current workspace. Use separate Studio
processes to target multiple projects from the terminal.

### Render a cinematic sequence

With the project and scene open in desktop Studio, discover sequences and render
one through the workspace command. The job uses the same saved profile and scene
evaluation as the Animation panel and can run while the viewport is hidden.

```sh
adastudio command editor.movie get --project ./Castle --format json
adastudio command editor.movie start --project ./Castle --sequence-id TAKE_ID --profile draft --name castle-draft --format json
adastudio command editor.movie status --project ./Castle --job-id JOB_ID --format json
```

Pass `--path Assets/Castle.ascn` to target a different open scene. Pass `--time 4.0`
on Start for a single framing-only PNG. To edit, take a version-1 object from
`get` under `sequences`, make a change, and send it as a JSON file using
`editor.movie apply --revision REVISION --sequence-file sequence.json`. Read a
fresh revision after each edit. Use `editor.movie cancel --job-id JOB_ID` to
cancel the current job. MCP exposes the same actions under `editor.movie.*`.

## Write a project command in AdaScript

Open your project in Ada Studio on Windows or macOS. Save the example function
in `Commands/SceneCount.ada` inside the project.

```ada
@command(group: "game", name: "scene-count", description: "Count entities in the active scene.")
func sceneCount(editor) -> Int {
    return editor.entityCount;
}
```

You can run these commands from the project directory or any of its subdirectories.

```sh
adastudio command
adastudio command game
adastudio command game scene-count
adastudio command game scene-count --format json
```

The first two calls list the available groups and command arguments. The count
includes unsaved edits to the active scene. In JSON, the number appears under
`result`. From another directory, add `--project <project-root>`.

Use a synchronous AdaScript function. Parameters of type `String`, `Int`, or
`Bool` become required named arguments. Pass values as `--name value`
or `--name=value`. Quote values with spaces, and pass Booleans as `true` or
`false`. `--project` and `--format` are reserved. Keep each group and command
name unique within the project. Separate group segments with dots, as in
`game.scenes`. The `editor` groups belong to Studio.

Use `editor` as the first parameter for a command that needs the active scene.
It supplies `scenePath`, `sceneRevision` and `entityCount`.
`editor.createEntity(name, x, y)` stages entities in the document. Studio
commits a successful batch together and you can undo it in one step. If a
script fails, Studio discards its staged changes. Omit the `editor` parameter
for a command that only needs the project open.

Studio picks up changes when you save a command file. Command files are
editor-side scripts and stay out of game exports. An invalid command or
argument produces an error and a nonzero exit status.

## Terminal agent setup and offline references

`adastudio mcp` bridges an MCP stdio client to the desktop editor. Use
`mcp --project <directory>` to pin Studio's project-scoped editor tools
to one open workspace.
`mcp configure <client> --project <directory>` stores that selection.
Use
`mcp configure --list` for supported clients and
`mcp configure codex --dry-run --format json` to preview registration.
`setup <client>` also installs bundled Ada skills. Clients include Antigravity,
Claude Code, Codex, GitHub Copilot CLI, Grok Build, OpenCode, Qwen Code, and VS Code.
`setup all` uses installed clients on PATH. The VS Code adapter writes the
default editor-managed profile. Use `copilot` for the native Copilot profile.
JSON-based adapters preserve existing settings and comments. Use `--dry-run`
to see which file or command the setup will use.
`skill list` and `skill show <id>` read bundled skills. Use `--client`
with skill installation, refresh, sync, enable, disable, and removal.

`docs toc`, `docs search <query>`, and `docs <article-id>` use the bundled
catalog offline. `docs cache add <release-tag>` downloads a published catalog.
`docs --version <release-tag>` and the same option on article reads select
a cached version. `docs cache clear [<release-tag>]` removes downloaded versions.

## Project assets, plugins, and account

`projects create <name> --project <parent-directory>` creates an AdaScript
project. `projects list`, `add`, `remove`, `open`, `info` and `verify`
use the Studio project store and validator. Unregistering a project preserves
its files. `projects close --project <directory>` closes the running project
window after its changes have been saved in Studio.

`projects pin` and `unpin` change a registered project's priority.
Use `projects report` to check registered locations and `projects audit`
to validate a selected project. `projects size` reports its file bytes,
`projects require` checks the minimum version, and `projects upgrade`
persists the current project metadata format. `projects clean` lists the
generated CLI build directories. Pass `--apply` to remove those directories.
`projects exec --project <directory> -- <executable> [args]` runs one
executable with explicit arguments in that project's directory.

`projects clone <url> --project <new-directory>` clones and registers an
Ada project. `projects link vcs --url <origin>` and `projects unlink vcs`
manage the selected project's Git origin. `projects link cloud <page-id>`
associates the project with a publication page owned by the active Ada Cloud
account. `projects unlink cloud` removes the local association and preserves
the page and its published releases. Use
`projects export --output <ZIP>` and `projects import <ZIP> --project <new-directory>`
for the portable AdaScript scene-project format. See the format's existing
scene, source, resource, and file-size limits in the Studio guide.

`assets export <asset-relative-path> [...] --project <directory> --output <bundle>`
packages recognized asset files and local glTF dependencies. `assets inspect
<bundle>` shows its manifest. `assets import <bundle> --project <directory>`
adds the files and rejects an existing destination file before writing.
`plugin list`, `install <ZIP>`, `upgrade <ZIP>`, and `remove <id>` manage
project-local Studio Tool packages. `plugin changelog <id>` reads the installed
package's optional `changelog` text. Pass a Store asset UUID instead of a ZIP
for `install` or `upgrade`. `--version <x.y.z>` verifies the version currently
published under that UUID, and `--version latest` selects that published version.
The Store endpoint exposes one version per asset. Store upgrades require an installation from that same Store asset. The CLI uses
Studio's package validation and ownership checks. Open Studio's settings to grant access to a
newly installed tool.

`auth login` opens Ada Cloud sign-in and saves the account in the platform
credential store. `auth accounts` lists saved account IDs for the configured
server. Use `auth switch <account-id>` to select an account, or set a preferred
account with `auth default <account-id>` and run `auth switch` without an ID.
`auth status` shows the selected account. `auth consumers` lists the active
account's server sessions and `auth revoke <session-id>` revokes a listed session.
`auth logout` revokes all sessions associated with the selected account. If the
server has already rejected the credentials, logout clears the expired local
session and reports that remote revocation was unavailable.

`analytics status`, `opt-in`, and `opt-out` manage local consent. Analytics
reporting currently has no service endpoint.

To add a terminal command, create a user-managed symlink to the bundled
`adastudio` executable. Studio does not change PATH or install files automatically.

## Use Ada Asset Store from the terminal

Use a Studio desktop build that lists `store` in `adastudio --help`. All commands
below work outside a project. A public download needs no account. For example,
download the [TinyASR speech models](https://store.adaengine.org/store/assets/cfed3106-ce90-4723-8b35-c767d35c0d9a)
to a new file in the current directory.

```sh
adastudio store download cfed3106-ce90-4723-8b35-c767d35c0d9a --output ./voice.zip --format json
```

Check `details.path`, `details.bytes` and `details.sha256`. Compare the digest to
the publisher's release before using the package. Studio leaves an existing
destination untouched and never runs or extracts the ZIP. A download does
not install a plugin or enable speech input.

### Sign in and find your listings

```sh
adastudio auth login
adastudio auth status --format json
adastudio store mine --format json
```

Complete the first sign-in in your browser. Later agent commands use the selected
Studio account. Keep passwords, browser cookies and tokens out of commands and
manifests. Windows uses Credential Manager and macOS uses Keychain. Linux
requires a desktop browser, xdg-utils, an unlocked Secret Service and
`secret-tool` from libsecret. Allow the browser to open the Ada Studio callback.
If another app handles `adaeditor` links, check your desktop URL associations.
A headless agent can use an existing unlocked session. Public downloads and
local validation also work without signing in.

Read the listing ID, title, version and public URL from each item in `entries`.
Use `auth accounts` and `auth switch <account-id>` to change the active account.
The CLI pairs the production and test Cloud servers with their respective stores.

### Publish a free ZIP

Put `cover.png`, `bridge.zip` and the following `asset.json` in one directory.
Choose a license that applies to all content you distribute and include any
required notices in the archive.

```json
{
  "title": "Bridge kit",
  "authorName": "Example Studio",
  "description": "Wooden bridge pieces for a riverside level.",
  "category": "3d",
  "assetType": "asset-pack",
  "license": "MIT",
  "version": "1.0.0",
  "tags": ["bridge", "wood"],
  "cover": "cover.png",
  "gallery": [],
  "archive": "bridge.zip"
}
```

Paths resolve relative to the manifest. Use up to eight tags of 30 bytes each,
one cover, up to eight distinct gallery images and a ZIP of at most 300 MB.
Each still PNG, JPEG or WebP may be up to 5 MB. Optional `sourceURL` and
`documentationURL` fields accept HTTP or HTTPS links. Asset types are
`asset-pack`, `addon` and `project-template`. Select a supported license from
`MIT`, `Apache-2.0`, `CC0-1.0` and `CC-BY-4.0`.

```sh
adastudio store publish --manifest asset.json --dry-run --format json
```

A dry run checks local fields, paths, sizes and file signatures offline. The
server verifies image decoding, ZIP contents and account permissions during
upload. Only run the next command with the creator's permission and confirmed
distribution rights. It publishes immediately.

```sh
adastudio store publish --manifest asset.json --confirm-rights --format json
```

Save `details.id` and `details.url` from the receipt.

### Update the same listing

To edit the description alone, put `{"description":"Now includes build instructions."}`
in `changes.json`. To replace the ZIP, use a different version and a new archive
path, for example `{"version":"1.0.1","archive":"bridge-1.0.1.zip"}`.
Replace `<uuid>` with your listing ID.

```sh
adastudio store update <uuid> --manifest changes.json --dry-run --format json
adastudio store update <uuid> --manifest changes.json --confirm-rights --format json
```

An update retains omitted fields, images and ZIP. An empty gallery explicitly
removes gallery images. The online step checks ownership and compares the
version with the current listing. Avoid simultaneous edits to the same asset.
On a nonzero exit, read `diagnostics`. After a lost connection or an uncertain
write, run `store mine` and inspect the listing before retrying to avoid
publishing a duplicate.

## Android

Standalone Studio can export AdaScript AOT and Swift AdaEngine App projects to
Android APKs. `export --target android --device <adb serial>` also installs and
runs; `--emulator <AVD name>` boots an available AVD first. `--product` selects a
Swift executable product. See [Android export and run](doc:StudioAndroid) for tool setup,
signing, supported manifest shapes and the validation boundary.
