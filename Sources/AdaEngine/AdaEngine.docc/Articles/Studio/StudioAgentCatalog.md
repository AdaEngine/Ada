# Agent catalog

## Configure a scene from Agent Chat

On desktop, connect an ACP agent that supports project MCP and enable **Editor MCP**
for the project. The connected agent can read and change the [Audio Mixer](doc:StudioAudioMixer),
[shader assets and bindings](doc:StudioShaderEditor), and [terrain](doc:StudioTerrain).
Name a scene or asset and describe the result. For example, ask it to set the
footstep source to SFX with a 5% pitch spread, set a sprite's frost strength to 0.4,
and generate hills on the Valley heightfield using seed 42. Keep the terrain scene
active so Studio can rebuild and verify it. Use the agent's returned revision and
diagnostics to check which changes were applied. Save changed scenes from Studio.

Open **Agent Settings** from the application menu. The **ACP Registry** section
finds local agents and loads the [official ACP Registry](https://agentclientprotocol.com/get-started/registry).
Open [ACP connection arguments and environment](doc:StudioAgentCatalog#ACP-connection-arguments-and-environment) to customize a local agent's launch.

- **Add & Connect** registers an existing ACP executable, selects it for all projects,
  and starts the connection without sending a message.
- **Install & Connect** installs the registry distribution, selects it globally and connects in the current project.
  For discovered Codex and Claude CLIs, this action appears directly beside the found CLI
  and installs the matching ACP adapter.
- **Connect** selects an already added agent, saves its connection globally in `Application Support/AdaEditor/Agents/settings.json`,
  creates a new chat session and starts the ACP connection. The selected agent and any
  connection or authentication error are shown in the catalog. Open **Agent Chat** to chat.
- **Remove** removes the catalog registration. The executable and global connection
  settings are retained, so existing sessions can continue using the agent.
- Without an open project, these actions appear as **Add & Use**, **Install & Use**
  and **Use Agent**. They save the global selection without starting a project session.
- **Refresh** repeats discovery and reloads the registry. A saved catalog and local
  discovery remain available if the registry cannot be reached.

Discovery checks PATH, Homebrew, user CLI directories, NVM installations and
Codex.app. Codex and Claude CLIs are recommendations: they require their ACP
adapters. Already installed adapters can be added directly. Gemini CLI, OpenCode,
GitHub Copilot and Sloppy ACP are also recognized.

On Windows, discovery also checks Sloppy's local installation and Codex Desktop's
versioned executable folders under `%LOCALAPPDATA%/OpenAI/Codex/bin`. Empty folders
left by updates are ignored; the newest executable is preferred. Refresh rereads
the Windows environment and rescans these folders without restarting Studio.
Adapter launches include current host/application paths even when their saved
PATH refers to a removed Codex version. Added agents also show the executable
path detected by the current scan.

Node agents require Node.js/npm; Python agents require uv. The installer uses
private installation directories rather than global package installations. macOS
binary distributions support zip, tar.gz and tar.bz2 archives. SHA-256 is checked
when supplied by the registry. Archives containing links or unsafe paths are
rejected with a manual-install message. Packages with ambiguous executable names
also require manual configuration.

Registry metadata and registrations live in
`~/Library/Application Support/AdaEditor/Agents`. Installation does not sign in,
copy credentials, or send prompts. Authentication and subscriptions belong to the
agent, as described in [Zed's external-agent documentation](https://github.com/zed-industries/zed/blob/main/docs/src/ai/external-agents.md).
Local processes are supported on macOS and Windows; iPad displays an availability message.

Validation:

```sh
swift test --filter EditorAgentCatalogTests
ADAEDITOR_ACP_LIVE_TEST=1 swift test --filter EditorAgentCatalogTests/liveInstall
```

The opt-in live test downloads the official registry, installs Codex ACP in a
fresh temporary directory, performs `initialize`, terminates the process, and
removes the installation. It does not authenticate or send a prompt.

If the registry names an npm version that has not been published, an `ETARGET`
response triggers a lookup of the same package's published stable release. The
installer pins that exact version and displays the actual installed version in
the catalog. Other installation failures do not trigger version substitution.
For diagnosis only, `ADAEDITOR_ACP_TEST_CODEX_VERSION` can override the registry
version in the opt-in live test.

Agent connection settings, permissions and skill search directories apply to every project.
They can be edited without an open project. Relative working and skill directories resolve
against the current project; chat histories and file access remain project scoped.
On first use, an existing project agent command is imported if no global settings have been
saved yet. Subsequent projects cannot override the global selection; project metadata is preserved.

## ACP connection arguments and environment

In desktop Studio, open **Agent Settings → ACP Connection**. Choose **Add Argument**
and enter one item per row in the order the agent expects them. With `node` as the
agent executable, enter `--conditions=development` in one row and the path to your
installed ACP adapter's entry script in the next. A path such as
`C:\My Tools\Codex, ACP\dist\index.js` fits in one row. Studio passes spaces,
commas and quotes literally. An empty row passes an empty argument.

Choose **Add Variable** to enter a name and a value. For example, with the Codex
ACP adapter, enter `CODEX_PATH` as the name and the full path to an installed
Codex executable as the value. Edit either field in place. Use the remove button
beside a row to remove that argument or variable. A variable can have an empty
value, and each variable needs a unique name.

Select **Save Agent Settings** to save both lists. The next agent process started
with these settings receives the changes. If a field shows an error, correct the
entry and save again.

## Built-in game building workflow

For the hosted agent, see [Ada AI tools and permissions](doc:StudioCloudAI#Working-with-project-tools).
To add your own tools, see [connect a local MCP server](doc:StudioCloudAI#Connect-a-local-MCP-server).
On Windows, see [connect Blender MCP to Ada AI](doc:StudioCloudAI#Export-a-model-from-Blender-on-Windows).

`ada-game-builder` is bundled with Studio for desktop and mobile agents. Every
desktop prompt advertises discovered workflows; mobile prompts advertise the
bundled catalog. Agents load matching instructions with `editor.skills.read`
using `id: "ada-game-builder"`; `editor.skills.list` also exposes the workflow.
No per-project installation or manual skill selection is needed for discovery.
The catalog instructs agents to load matching workflows; actual selection depends
on the agent following that guidance. Full instructions are loaded on demand.

The workflow covers a playable loop, persistent scene/script/resource wiring,
2D/3D authoring, desktop/touch controls, HUD and restart, and separate build,
simulation and visible Play checks. It reuses the current AdaScript or Swift
project and tools advertised by the host. It does not add engine capabilities.
Pixel-art sprites and animation strips are covered by the bundled
`ada-pixel-art` skill: locked palettes (including user palettes extracted from
reference images), layers, Aseprite-compatible sheet metadata and GIF chat
previews — see [AI-assisted pixel art](doc:StudioAgentPixelArt).

For multi-session games, it reuses project design/progress notes and records
remaining checks. It does not require a new planning ceremony for each feature.
The public [make-game workflow](https://github.com/PlayableIntelligence/game-creator/tree/main/skills/make-game)
was reviewed as a reference for game-development phases and iteration; the
bundled instructions are written for AdaEngine's own authoring and runtime paths.

A bundled genre library backs the workflow: 69 genre skills plus shared
matching, mashup and art-direction skills, loaded on demand when a brief names
or implies a genre. See [Genre skills for game-building agents](doc:StudioAgentGenreSkills).

For a focused request, ask the agent to try a mechanic, design a level or quest,
trace a rule, check the economy, analyze a playtest, plan regressions or assess a demo.
For game feel, describe one action that seems late or unclear and what must stay the same.
See [Game development workflows](doc:StudioAgentGameWorkflows) for examples in Swift and AdaScript.

Three more skills cover the game's own interface: the order of work, the HUD
elements each genre expects, and tested building blocks (bars, counters,
minimap, textured buttons, button sounds). See
[Game interface skills for game-building agents](doc:StudioAgentGameUI).

## Studio interaction flows

Use a separate macOS workbench session to replay [Studio interaction flows](doc:StudioInteractionFlows) from YAML. The same file can run through the CLI or the host's AdaMCP tool.
