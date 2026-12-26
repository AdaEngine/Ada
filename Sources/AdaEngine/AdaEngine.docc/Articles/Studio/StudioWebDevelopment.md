# Develop Ada Studio for the web

Use the real local Cloud stack for development. A static HTTP server cannot create
or save projects: WebUI sends same-origin requests to `/v1/*`.

## Start a prepared workspace

Run `npm run dev` from the AdaEngine root or `Editor/WebUI`. Both commands
build the current WebUI, start the local Cloud services and serve the Player
if you have exported it. Open <http://localhost:8080/create> once the launcher
prints the Playground URL. Use Ctrl+C to stop the stack. Stop a running
instance before launching another one against the same ports and state.

Changes to WebUI source, assets, index.html and Studio translations trigger
a rebuild. Refresh the browser after the rebuild message. Restart the command
after changing server scripts or configuration. Pass `npm run dev -- --no-watch`
for a single build followed by serving. Use `npm run dev -- --check` to check
the prepared files and tools without building or starting services.

### Windows and WSL

Install the frontend dependencies in `Editor/WebUI` on Windows. The launcher
uses Windows Node for builds and the default WSL distribution for the Cloud
stack. Prepare the virtual environment, service binaries and dependencies
inside Linux. By default the server command is
`.local/venv/bin/python scripts/dev-cloud.py`, run from `Editor/WebUI`.
Use Linux paths for server arguments such as `--player` and `--website`.

Optional machine settings go in the ignored `Editor/WebUI/.local/dev.json`.
For example, point the build at panels from a sibling website checkout.

```json
{
  "distribution": "Ubuntu",
  "panels": "../../../ada-website/dist-panels"
}
```

The `panels` path and optional `agentRoot` are relative to WebUI on the Node
host. An explicit `ADA_CLOUD_PANELS_DIST` takes precedence. Set `agentRoot`
only when targeting a Player from a separate engine checkout. Agent resources
and their native source fingerprints are read and validated in that checkout.
Omit it to use this repository.

If you already maintain a Linux environment outside the checkout, set
`"profile": true` and put its launch command in `.local/dev-cloud.sh`.
The launcher runs this file with Bash inside WebUI. Export the environment
there and finish with `exec "$HOME/path/to/venv/bin/python" scripts/dev-cloud.py "$@"`.
Keep the existing `--state` directory to reuse local accounts and projects.
Keep credentials outside the repository and all served directories.

## Setup (macOS)

The sibling `adaengine-service` checkout is required, together with Swift,
PostgreSQL 17, Redis, Java 21 and Kafka. PostgreSQL and Redis default to their
Homebrew paths. Set `KAFKA_HOME` to an unpacked Kafka distribution; the launcher
also recognizes the existing Cloud checkout's `.local/ugc-tooling/kafka_2.13-4.1.2`.
Python 3 with `venv`, Node and installed WebUI npm dependencies are required.

```sh
cd /path/to/AdaEngine/Editor/WebUI
npm install
npm run dev:setup
npm run dev
```

For another Cloud location, pass `--cloud /absolute/path` to both commands after
`--`. `npm run dev -- --check` checks prerequisites. The Cloud build uses its own
scratch directory; it does not delete or modify the Cloud checkout's shared build.
Cloud sign-in/account/publication panels are built from adawebsite and embedded
in the same Playground shell. The existing adawebsite `dist` supplies legacy static assets; pass
`--website /absolute/path/to/adawebsite/dist` if needed.

- Playground: <http://localhost:8080/games>
- Create: <http://localhost:8080/create>
- My projects: <http://localhost:8080/projects>
- Sign-in/account: <http://localhost:8080/account>
- Publications: <http://localhost:8080/publications>
- Local email codes: <http://127.0.0.1:28088/>

The local launcher adds an **Open test inbox** shortcut on the account page and
next to the email code field. Its label follows the app language. This shortcut
is injected only while serving local development HTML and is absent from exported
frontend files.

Use a disposable email such as `developer@example.test`. Sign-in uses the real
Identity service, PKCE and its normal cookies. Draft development legal documents
are shown inside Playground. No external email is sent. Sign-in restores a safe
Playground destination automatically.

To reopen the same account in another browser, copy the previous test address
from the inbox and select **Send code** on the account page in that browser.
Refresh the inbox to see the new code. The inbox keeps the previous addresses
visible after their codes expire in ten minutes.

The `127.0.0.1:8080` entry redirects to `localhost` so the Player
can use a different hostname and never receive Cloud cookies.

All ten Cloud executables run locally, with one PostgreSQL database per service,
Redis and Kafka. S3 is emulated by Moto; acknowledged object writes are mirrored
to disk before their success reaches Cloud and restored at the next start. This
is development storage, not acceptance of an external S3 provider. Publishing
and multiplayer are disabled. AI uses the actual gateway; no provider is
configured by default. Set `STUDIO_PROVIDERS` and its named key environment
variables to exercise a provider, following the Cloud `docs/studio-web.md` guide.
The launcher never saves those keys.

### Use your ChatGPT plan locally

Use the development launcher on the same machine as your browser. Existing
installations should run `.local/venv/bin/python -m pip install -r scripts/dev-requirements.txt`
from `Editor/WebUI` and restart the launcher. For a custom environment use the
Python interpreter that starts the server. On Windows with WSL, keep the state
directory in a private Linux filesystem and enable localhost forwarding.

1. Sign in to your local Ada account and open **Your assistant → ChatGPT plan**.
2. Select **Continue with ChatGPT**. Allow the popup and approve plan use for
   Ada Playground. Return to the original window and choose an available model.
3. Select **Continue**. Check **Using ChatGPT plan** near the composer before
   sending. Requests use the selected ChatGPT account's allowance or credits.
   **Manage usage** opens ChatGPT settings. No Ada AI credits or API key are needed.
4. In a 3D project with tool permission set to **Ask**, request “Add one cube
   named Test Cube.” Review the proposed edit, approve it and check the scene
   hierarchy. Use **Undo** to remove the cube. Declining leaves the scene alone.

The local server sends conversation context, supported images, editor tools and
tool results to OpenAI. Project and chat saves continue through the development
workspace. The launcher keeps private registration and session files under
`chatgpt-plan` in its state directory. Keep that directory private and outside
web roots. Returning to the same Ada account can reuse its connection. Use
**Change ChatGPT account** to switch, or **Disconnect** to remove local tokens.
If revocation cannot be confirmed, disconnect the app in ChatGPT settings too.
Signing out of Ada alone leaves the saved connection available to that owner.

If you close the popup, start again. The callback uses a free port on
`127.0.0.1`. A refused connection on Windows can indicate that WSL forwarding
is unavailable. Retry a failed catalog load before signing in again. Account
policy and usage limits can still prevent a listed model from completing a turn.
Choose another billing mode explicitly if needed. This flow is independent of
Codex CLI and does not enable a hosted site or a static preview.

Playground keeps the same turn open across model requests and tool actions until
the assistant finishes, you press **Stop**, or an interruption ends the run.
Long runs can continue past 40 model requests. After stopping an agent, you can
inspect its saved edits and continue in the same conversation. Provider usage
limits and the development server's timeouts still apply.

To verify a long turn locally, activate the development Python environment and
run the fixture from `Editor/WebUI/scripts`. Set `ADA_PLAYGROUND_AGENT` to the
absolute path to the Swift worker built for your local launcher. On Windows,
run this command inside WSL.

```bash
ADA_PLAYGROUND_AGENT=/path/to/PlaygroundAgent python -m unittest -v \
  test_dev_agent_loop.LoopTests.test_long_turn_completes_after_45_tool_rounds
```

The fixture runs the real worker and local bridge through 45 tool actions and
a final reply using deterministic model responses.

### Local Codex instead of an API key

The local development launcher can connect an installed Codex CLI to your
ChatGPT account through Studio Web. Enable device code authorization in your
ChatGPT security settings if needed. Workspace accounts may require an
administrator to enable it. See [Codex authentication](https://learn.chatgpt.com/docs/auth#login-on-headless-devices).

1. Sign in to Ada Cloud on the local Playground and open **Your assistant**.
2. Open **Your API key** and choose **Codex** under **Provider**.
3. Select **Sign in to Codex by device code**, then **Copy code**.
4. Select **Open OpenAI sign-in** and enter the code on the OpenAI page.
5. Return to Studio, choose a model and select **Continue**.

The model list updates in the open dialog. If a code expires, select **Get a
new code**. Closing the dialog cancels a pending code. Your Ada Cloud account
keeps access to the connection when you next start the same local setup. The
Codex CLI stores the ChatGPT sign-in on your development machine. This option
is available on the loopback launcher and requires no API key.

For an existing CLI sign-in (`codex login`), the launcher also accepts:

```sh
npm run dev -- --codex
```

In **Your assistant**, open **Your API key** and choose **Codex** to use that sign-in.

Codex returns structured requests for the existing browser tools. The browser
executes them with its current plan/build filtering, approvals, document history
and Undo. Each provider step uses an ephemeral read-only Codex thread in an empty
development directory; shell, MCP, plugins and host workflows are disabled.
Provider text becomes visible when that structured step finishes. Stop cancels
the local process when the stream disconnects. Model access and usage limits
belong to the signed-in Codex account; a model catalog alone does not prove access.

`npm run test:codex` is an explicit live check that consumes a small Codex turn.
It verifies Cloud admission, origin rejection, a real Codex tool request, and
execution/Undo through the production document tool. Unit tests do not call Codex.

Data, secrets, logs, Python dependencies and build caches stay in ignored
`.local/`. Ctrl-C stops the processes it started and keeps data. A busy port
causes startup to fail before any service starts. No system services are installed.
Use a separate `--state /absolute/path` and matching `--bin-dir` for disposable
experiments; never delete a state directory containing projects you need.

Ports: edge 8080, Player 8081, APIs 28081–28087/28089–28091, inbox 28088,
PostgreSQL 25432, Redis 26379, Kafka 29092/29093, S3 29000/29001. All bind to
loopback. PostgreSQL uses local trust auth inside this development-only cluster.

## Scene and Play

Export the real fixed Player with the matching Swift 6.3.2 WASM SDK and Tint:

```sh
python3 ../../script/export_studio_web.py \
  --swift /path/to/swift-6.3.2-RELEASE.xctoolchain/usr/bin/swift \
  --output "$PWD/.local/studio-web" \
  --scratch-path "$PWD/.local/player-build" \
  --studio-origin http://localhost:8080
```

Restart `npm run dev` after the export. The Player runs at
<http://127.0.0.1:8081/studio-preview.html>, isolated from the Studio hostname.
The launcher does not substitute a fake renderer if the Player is absent.
`--player /absolute/path` selects another prepared export. UI-only changes need
`npm run build` and a browser refresh; Cloud and Player do not need rebuilding.

## Checks

```sh
npm test
npm run test:dev
npm run test:cloud
# With no stack running, also exercise a complete stop/start:
npm run test:cloud -- --restart
```

The dev suite exercises API routing and object persistence across real Moto
restarts. The Cloud smoke uses a disposable account and the actual 3D template,
checking authentication, create/save/read, idempotency, conflicts and origin
rejection. `--restart` also owns the launcher and checks database, session and
project persistence after a full stop/start. It stops its stack when finished.
The default smoke expects no configured AI providers. Browser scene acceptance
additionally requires WebGPU and completed Player frames.

## Single frontend entry

`/studio/` is a legacy URL; `/studio/*` remains the static asset prefix, not a
second app. The HTML base keeps artwork, assistant resources and panel modules
working from every deep link. Games and Create keep the original robot design.
`/games/create` and `/cloud/projects/*` remain compatibility aliases. `/cloud`
continues to accept OAuth and native desktop callbacks before normalization.

Build `adawebsite` with `npm run build:cloud` for an assembled distribution, or
build its panels with `npm run build:panels` then run WebUI's `npm run build`.
`ADA_CLOUD_PANELS_DIST` selects a panels build in another worktree. The WebUI
build fails with a clear setup error if panels are absent. Both the hosted edge
and local launcher serve all public routes from the same WebUI HTML entry.
Private workspaces and publication records retain separate IDs and APIs.

Local browser acceptance (Maestro/Chromium, with the launcher already running):

```sh
maestro test --platform web --headless test/flows/playground-navigation.yaml
maestro test --platform web --headless test/flows/playground-account.yaml
```

The account flow is restricted to localhost and asserts that legal documents are
non-binding drafts. It uses a disposable email and the local mailbox, then creates
a test workspace. It does not run a paid AI request, subscribe or issue a refund.

## Interface language

WebUI uses the native Studio `en.json` and `ru.json` catalogs and the same
`AdaEditor.language` preference (`system`, `en`, `ru`). Settings changes refresh
mounted panels, Cloud account forms and CodeMirror search without discarding
input. Object names, source code, chat messages and other project content remain
as authored. New template names use the language selected when created.

Use `t()` for UI labels and `LocalizedError` for application-authored failures.
The build checks source literals (including escaped Unicode) for hardcoded Russian
and requires both translations. The embedded Cloud panels emit their message keys
in `cloud-panel-messages.json`; rebuild panels before WebUI when changing them.
Run `npm run check:localization`, `npm test`, `npm run build` and
`python ../../script/check_studio_localization.py`. The DOM tests cover live
language changes, input and search preservation; they do not replace visual QA.

Create shows 2D/3D and single-player/multiplayer choices. Dimension selects the
initial template; both choices travel with the first agent request. Multiplayer
is a design request and does not enable a networking service by itself. Local
English/Russian phrase completions appear after a short typing pause; Tab accepts,
Escape dismisses, and Enter sends only the actual draft. Bundled examples remain instant; arbitrary drafts use the selected Local Codex model
through a separate tool-free completion request, preserving the typed prefix.

## Composer attachments

Create stages up to four files locally before a project exists. Picking multiple
files, pasting images/files and dropping files use the same atomic import path.
The first Send creates a snapshot containing the imported assets and attachment
metadata; admission or Cloud failures retain the draft. Removing a chip removes
its chat context while keeping an already imported project asset.

Images: PNG/JPEG and WebP (converted to PNG); models: GLB/VOX; audio: WAV/OGG,
plus MP3/M4A/AAC/FLAC decoded by the browser into PCM16 WAV. Browser codec support
is required for conversion. Limits: 16 MiB per resulting asset, 100 KB for text,
63 MiB total before project creation. Audio is never shortened to fit.
Large images retain original pixels in the asset; a bounded JPEG thumbnail is
sent to vision-capable models. Model and audio files stay in the project for
inspection and use through the existing agent tools. Sending attachments alone
uses a localized default instruction. Unsaved staged files protect tab closing.

Tests exercise the production document/ZIP and agent request paths plus mounted
DOM picker/paste/drop/removal. Image/codec browser APIs are simulated in unit
tests; those checks do not establish live browser decode or native playback.

The launcher remembers a successful browser connection or a `--codex` launch
in the selected state directory's `development-options.json`.
`npm run dev -- --no-codex` disables Local Codex and its sign-in button for
later launches using that state directory. With a browser connection, the model
catalog is available to the Ada Cloud account that connected it. Inference always
requires Identity admission and the local origin.

Local Codex autocomplete waits for a 700 ms pause and sends only the draft, model,
language and selected game type to `/v1/ai/complete`. It uses an ephemeral thread
with tools disabled and the same Cloud identity/Origin checks as generation. It
never starts an editor run, creates a project or sends the completed draft. Tab
accepts; Escape dismisses. Typing, blur, caret/selection changes and model/context
changes abort stale requests. Results are bounded and cached for the mounted
composer; failures require another edit or an explicit Retry. CLI plan usage is
consumed by completion requests. Other provider modes retain local examples.
The focused input adds a masked animated gradient border plus a soft outer glow;
reduced motion keeps the highlight static.

Create remains available when an existing project is retained for Continue. Its
`homePrompt`, staged attachments and slash completions are separate from that
project's chat. Sending from Create explicitly saves the retained project and
creates a new snapshot with the new brief/assets. Failed save or creation keeps
both drafts; Continue restores the retained document, chat and Undo unchanged.

## Native authoring references

`assets/agent-contract.json` is generated by the noninteractive native Studio CLI.
It carries the supported Player component fields/defaults, exact input encodings,
compiler API signatures and native example sources. Frontend builds verify its
source fingerprints and refuse a stale snapshot. Refresh it after changing the
relevant native codecs, descriptors or compiler references:

```sh
python3 ../scripts/export-web-agent-contract.py --studio /absolute/path/to/AdaEditor
python3 ../scripts/export-web-agent-contract.py --check
```

The exporter runs before AppRuntime/window initialization. It does not open or
modify a project. Native example data still needs browser compatibility checks;
successful export alone is not proof of visible Play or agent autonomy.

Documentation tools return ranked matching sections with stable IDs; read a
returned ID with `editor_docs_read`, using `nextOffset` when present. Full legacy
article IDs still work. `editor_input_describe` lists named keyboard/mouse/gamepad/
touch bindings. Author inputs as `{kind: "key", name: "space"}` through
`editor_project_configure`; it saves the native representation. Invalid bindings
are rejected before document/Undo changes, including metadata writes and patches.

`editor_project_apply` stages source/configuration files and scene operations
against `editor_project_context.generation`. A newly declared `@component` can be
attached in that same transaction. Fields/defaults come from native descriptors
and the production source-schema parser. Complex physics, sprite, light and
environment payloads pass the actual Player Codable decoders before commit;
invalid or stale results leave document content and Undo untouched. Scene editing
preserves native 64-bit integers; use exact decimal strings in tool arguments
outside JavaScript's safe integer range. Ordinary integer fields use signed 32-bit values in the wasm32 Player;
explicit UInt64 masks retain their full native range.

`editor_examples_list/read` now expose complete browser projects. Use
`editor_examples_apply` for one Undo transaction including binary WAV assets;
reading an example returns asset metadata, never a base64 dump into model context.
The runner omits unsupported native HUD bindings and reports phase/score in logs.
The keyboard example queries `PlayerState` plus `Transform`, preserving its camera.

Saved, structurally validated and rendered are separate states. After each agent
mutation batch the mounted Player returns generation-bound load diagnostics.
Asynchronous AdaScript diagnostics carry the accepted Player revision; stale
responses cannot replace newer feedback. Rejected loads retain the last working
scene. `editor_play_input` targets the actual game's Input resource without a
mouse-focus prerequisite, and input/log/capture results are checked against the
originating project generation. Full gameplay verification still requires Play,
input, logs and visible frames.

For deterministic checks run `npm test` and `npm run build`. A separate QA server
exercises the real fixed WASM Player with bundled data only:

```sh
python3 scripts/check-agent-player.py --verify-native /absolute/path/to/AdaEditor
python3 scripts/check-agent-player.py
# Open http://localhost:38080/ in the in-app browser.
```

It adds no development routes or test hooks to the production app, requires no
Cloud credentials, and cannot establish a live Cloud/Codex autonomous-authoring
result by itself. Record that separate result in the decomposition map.
