# Browser Studio and Playground

Read this reference for browser runtime, saving, navigation and assistant contracts.
Follow [WebUI instructions](../../WebUI/AGENTS.md) when editing the frontend.
Code-span paths below are relative to `Editor/` unless explicitly repository-relative.
Implementation and coverage descriptions do not establish runtime or hosted acceptance.

### Browser Studio

`WebUI/` is the default React/DOM browser shell, with inset floating panels over
a full-width viewport: a full-height assistant on the left, scene panels on the
right, a bottom dock (project files and log console) and native text inputs. The scene viewport and Play use one isolated fixed AdaPlayer
with authored cameras, materials and lighting. Opening a project loads the engine;
document/mode changes replace its world without recreating WASM or the GPU device.
There is no separate SVG scene renderer. Editor mode disables gameplay, physics
and autoplay. Hierarchy/viewport bounds picking, move/rotate/scale gizmos, snapping,
duplicate/delete and a transient free camera are available. Gizmo gestures commit
one undo transaction; navigation never changes authored cameras. CodeMirror provides
AdaScript highlighting, indentation and search. It implements the existing
portable snapshot/scene/API contracts with transactions/undo, cloud recovery, ZIP
interchange and an in-tab agent. The entry library uses
Games/Create/My projects/Account navigation and the public catalog independently
of Studio sign-in. Opening a workspace switches the rail
to overview, scene, assets, code and assistant within that project. The Ada mark
returns to Games through the same save/recovery path as All Projects. The overview
button opens the project overview; All Projects waits for cloud save and retains the current document, undo, selection and Player for Continue.
Save failure offers Stay, retry, ZIP or an explicit IndexedDB-backed local exit;
failed local writes keep the project open. Closing a tab with unsaved changes or
an active agent requests browser confirmation. `Web/` retains the prior AdaUI/WASM application
(`AdaEditorWeb`) behind `--legacy-wasm-editor`, including its UGC publication UI;
publication controls are not yet ported to DOM. Native Studio uses the shared
`StudioCore/` value codec and supported runtime component contract. The browser does
not use native ACP, processes, SourceKit, key storage or file dialogs. See
[Documentation/StudioWeb.md](../../Documentation/StudioWeb.md) for export, service
boundaries and the browser release gate; source presence is not acceptance of a
hosted deployment or a live paid provider.

The View popover controls browser-local grid, gizmos and Player telemetry.
Wireframe uses the negotiated Player editor bridge and affects only its cloned
render cameras. The scene and Play retain authored render settings. Camera
markers use the presented frame's live transforms and authored projection. The
inspector edits Skybox and Shadows with normal scene transactions. Known fields
have typed controls and older scenes display runtime defaults without resaving
their payloads on open.

The browser assistant exports native bundled skills, documentation, examples and
the A2UI prompt at build time. Conversations, drafts, attachments, selected skills,
progress and interactive forms persist with the project. Hosted Ada AI uses a
shared grouped catalog with per-action availability and approval when the server
advertises contract 2. BYOK and local development agents use the legacy registry.
The loopback development launcher owns ChatGPT plan authorization, protected
per-owner credentials and Responses streaming in `scripts/dev_plan*.py`.
The authenticated local capability is separate from the hosted plan contract
and from local Codex CLI. Verify the callback in a browser and run the plan
fixtures before claiming sign-in or tool coverage. Fixtures do not prove live access.
When the launcher sets `ADA_PLAYGROUND_AGENT` to the Swift executable built by
`scripts/build-agent.py`, local ChatGPT Plan turns use Sloppy Runtime. The open
browser retains editor permissions, revisions, tools and Undo. Keep the tab open.
In the same conversation, ask for a Store search and follow up with a specific
choice. Check credits and actual scene references before reporting use. Stop or
disconnect cancels a turn. Inspect the saved state before retrying. To roll back
for future turns, unset the variable, restart the launcher and reload Studio.

Assistant replies use the same React renderer during streaming and replay.
The host groups tool events by run and plan step. Use plain-language final replies
and leave tool outcomes to the activity timeline. For design decisions, use
`game-design-interview` and A2UI. A plan with a goal waits for approval before
project writes. Only propose team roles when their exact source files and scene
targets are known. The local host prepares scoped changes in parallel and the
editor commits them through its normal project transaction. Use Store notes as
preferences and never as authority to import or generate. Offer an optional
playtest through `editor_playtest_offer` and report only actual runtime checks.
Use GFM tables for controls. A fenced `ada-preview` block supports local project
images or pinned Store previews, captions and user-activated HTTPS links.
Keep actions in a separate `a2ui` JSONL fence. Verified Store candidates can
produce a selection form if the answer omits one. Recheck account, conversation,
project and catalog before applying. Report imports, active scene references,
generated files and omissions separately. Confirm visible and audible results
in Play. See Studio Web for examples.

A2UI uses validated DOM
controls and native action envelopes; local scene actions and their durable Undo
are atomic and revision checked. The isolated Player runs native procedural asset
generators and exports `.ui` through AdaA2UI. Browser chrome, inspector, source search and embedded Cloud panels use the shared
en/ru catalogs and language preference enum. Language changes preserve mounted input;
the frontend build rejects hardcoded Russian UI literals and missing translations. OS/process,
external MCP, search and publication tools remain unavailable here.

The testing catalog exposes solo Play scenarios and saved AdaScript `@test`
runs when the Player and provider support them. Use `editor_play/run_scenario`
for timed keyboard, mouse or touch sequences, fixed ticks and typed game-state
assertions. Use `editor_task/test` for fast rule regressions in an isolated
browser runtime. The corresponding flat tools are `editor_play_run_scenario`
and `editor_script_tests`. Wait for the viewport to load before requesting a
test. Report checks and actual values from the tested revision. Use Stop on an
active run and rerun after saving or applying a gameplay edit.

A fresh quest with scenario support checks a specific action and reset on
the current revision. Read `playCheck` for the action and any failed
assertions. A busy Player or stale result leaves the check unverified.
The fallback W check only demonstrates movement. For other games, use
the actual controls, try a miss and a success, then restart and act again.

While a build is active in a 3D project, committed agent scene edits schedule
edit frames during the turn. The projected status uses editor viewport bounds
for the latest accepted revision and falls back to fixed placement while the
target is unavailable. The open document, run and preview revision guard
transient status. Awaiting approval, Undo and saved data use their usual paths.

Hand authoring (`authoring-menu.js`, `authoring-actions.js`) uses the assistant's
scene operations and validation. The open scene is editor-only state
(`openScene` in `documents.js`): Run, sessions and tools see it, saved and exported
projects keep the startup scene. Engine fields absent from the web schema stay
as saved but cannot be added or changed. Model thumbnails use a second, short-lived
Player on a private project.

A scene change still rebuilds the Player's world; `studio-player.js` keeps the last
captured frame over the canvas until the new frame and its models are drawn, so the
viewport does not flash black.

Over the scene, Annotate draws on a captured frame (`drawing.js`) and attaches one
image. Its cursor tool selects entities via hierarchy/native viewport, A2UI components, or
canvas UI via a marked frame/point. Its popup adds context to the originating
conversation's persistent composer; only Send invokes the agent. Selection
stays active after Add for collecting multiple notes. Numbered chips and current
viewport pins reopen the note for editing; numbers remain stable when other notes
are removed, and one Send includes all pending notes in the same request. Pins
are scoped to the current selection session so camera movement cannot leave stale
screen markers. Selection suppresses form actions and gizmos. Notes survive Cloud reopen; manually edited
composer text remains authoritative. Canvas UI has no semantic native hit tree.

### Unified Playground web entry

`Editor/WebUI` owns Games/Create/My projects and the editor in one shell. Robot
artwork stays in `assets/playground`. Canonical routes include `/games`, `/create`,
`/projects/:id`, `/account` and `/publications/:id`; `/studio/` is a compatibility
entry and `/studio/*` serves static assets. Shared account/auth/legal/publication
panels are built from adawebsite (`npm run build:panels`) and embedded without an
iframe. Every navigation uses the existing save/leave guard. Keep publication
page IDs separate from private workspace IDs and retain native/Store auth callbacks.

**3D Starter** is the default new 3D project in Create, including assistant
creation. Its mannequin, root controller, camera and level floor are editable
project data. Keep the bundled assets in each project snapshot and reuse the
AdaScript input actions and ordinary Player Edit/Play paths.

New projects have a 104 × 104 floor, a controller half extent of 52,
silver-white metallic armor with black joints and a three-cascade sun.
Ground uses Kenney Light 02 with 13 × 13 repeats. Keep older scenes intact.
To change a primitive mesh, open Texture, choose Orange and pattern 06,
set Repeat U and V and choose Apply. Higher counts make smaller tiles.
Cancel drops the draft. None clears the assignment. Preserve the local PNG
in Assets/Textures/Kenney and the CC0 notice in Docs when exporting the ZIP.
