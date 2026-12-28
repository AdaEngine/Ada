# Ada Studio Web

`Editor/WebUI` is the default browser editor: a small React/DOM shell with native
text inputs and inset floating panels over a full-width viewport. The full-height
assistant sits on the left, with scene objects and the inspector on the right.
The bottom dock holds the project files and the console, which reads the current
AdaPlayer log stream and viewport diagnostics. Both the scene viewport
and Play use the fixed `AdaWebPlayer` in one isolated iframe; the editor does not
draw a separate scene in SVG, Canvas or another renderer. Opening a project starts
AdaEngine asynchronously while the DOM controls remain available. There is no
user Swift compilation, native process runner, ACP subprocess, SourceKit or
credential-store dependency in the browser target.

Serve WebUI together with the Player from the matching web export. The animated
starter uses the Player's model animation playback component.

## Opening the first scene

Choose **Create → 3D Starter**. While the first scene opens, a miniature island
appears in the viewport. The files and assistant remain usable. Try typing a draft
in the assistant and leave it unsent until the scene appears. Your draft stays
in place. On a fast launch the scene may appear before the island finishes assembling.

The status describes the current step. A percentage measures the engine download
only when the browser knows the decoded size. Compressed downloads can show activity
without a percentage. A file count measures the resources loaded for this project.
After those files arrive, the Player prepares the first frame. **Play** and **Stop**
reuse the running Player and keep the previous scene visible while an update loads.

If startup fails, check the message, restore connectivity or enable WebGPU as
appropriate, then choose **Retry loading**. If an update fails after a successful
launch, the last frame remains visible. The system preference for reduced motion
keeps the island still.

Beside **Run**, open **Run Destination** and select **This browser**. That is
the Preview destination in both browser workspaces. Choose **Run** to start a
playable sample in the embedded Player. Choose **Stop** to return to editing.

## Playground entry point

The DOM WebUI now starts with the Playground library. Its rail has Games, Create,
My projects and Account. Games reads the public `/v1/catalog` independently of
Studio sign-in and AI availability; an empty catalog is shown honestly. Create
opens new 3D projects with **3D Starter**. The first scene has a humanoid, a
test ground, sunlight, and a sky. Choose **Run** in the scene toolbar
or **Play** from the project overview, then click the game view.
Use **WASD** or the arrow keys to walk and hold **Shift** while moving to run.
Press **Space** to jump and drag with the left mouse button to look around the
character. Movement follows the camera. The mannequin blends between idle,
walking, running and jumping and turns smoothly toward the new travel direction.
In new projects the mannequin wears silver-white metallic armor with matte
black joints. The sun casts shadows out to 96 units in three cascades.
Walking off the test ground returns the player
to its saved starting position. **Stop** returns to the editable scene.

Move the **Player** root to change where the character starts. Edit the
walk speed, run speed or camera distance in the corresponding scene components.
The project includes `Sources/ThirdPerson.ada`, the animated mannequin under
`Assets/Characters`, and the input actions in project metadata. The
controller uses the dimensions of the starter floor. When resizing the
floor, update the corresponding setting in the script. Save or export the
project as ZIP to take these editable files with the scene.

### Choose a prototype texture

Select **Ground** in **Scene objects**, open **Texture** on its 3D mesh,
choose **Orange** and select **06**. Set **Repeat** to 13 on both U and V.
Choose **Apply**, then **Run** to inspect the orange grid. Higher values
fit more copies of the image across each face. The mesh color tints the
image. Choose white for the original colors.

The new floor spans 104 × 104 units. Its **Light 02** grid repeats 13 times
on each axis, placing major lines four units apart. Keep the controller's
half extent at 52 for this floor. Existing scenes keep their sizes, materials
and lighting. You can apply textures to their primitive meshes too.

**Cancel** or Escape discards the draft. **None** followed by **Apply**
removes the texture while keeping the tint. Undo restores the previous
assignment. Applying a texture copies the PNG to `Assets/Textures/Kenney`
and the Kenney CC0 notice to `Docs`. These files travel with the ZIP.
If an image is missing, the mesh retains its tint. Select the pattern
again and apply it to restore the file.

### Make a third-person game with one request

Open **Create** in a desktop browser with WebGPU and a connected assistant.
Choose **3D**, **Single player** and Build. Send a short description in English
or Russian. For example, try “Make a night forest where I collect five fireflies
to light a beacon.” Leave attachments and explicitly selected workflows empty
for this first request. Approve the project import if you use Ask mode.

The assistant can assemble a collection game, a jumping course or an escape
from a pursuer. It can choose a straight, curved or zigzag route, two to ten
items or segments, a midway checkpoint for jumps, or a key for an escape.
Available settings include forest, ice, lava, rooftops, ruins and a space station.
Try “Jump between four rooftops and save my place on the blue roof.”
Other ideas still use the general authoring tools. Providers must support
reading and applying browser examples to use these adventures.

Choose **Play** and click the game to focus it and allow audio. Use **WASD**
or arrows to move, **Shift** to sprint, **Space** to jump and **R** to restart.
Each firefly disappears once. Watch the counter advance from zero to five and
the beam appear at the beacon. Walk back through an empty spot and make
sure the count stays put. Leave one firefly behind. At four, the beacon
should still be dark. After victory, press **R** and collect the first light
again. You should see one of five.

On the first import, a browser with Play scenarios can check movement,
one pickup, jump or capture, and a reset in a separate game instance.
Read the reply to see which checks ran. With limited tools the check may
only confirm movement. Try the full route yourself. Listen for music and
short reward sounds if enabled. Ask for a silent game if you prefer it.

Stop and move a pickup under **Treasures**. Run again to collect it at its
new position. The game keeps its rules in `Sources/Adventure.ada`, display
bindings in `Sources/Feedback.ada`, interface in `Assets/UI/Quest.ui` and
the generated score in `Assets/Audio` when needed. A movement check
does not validate the full route, appearance or soundtrack. Generation time
depends on the provider and browser, especially on first load.

#### Find and replace the assets

The assistant checks a curated, dated selection of free CC0 packs from Ada
Asset Store before making missing artwork or audio. For the forest, look
under `Assets/Store` for the Mini Forest archer, trees and an animated insect.
The game adds the glow and collection rules. A station can use SpacyLoop.
Without a suitable music loop the game can compose one locally. Ask for
Store-only media to stop the import if a required role cannot be filled.
A failed download says nothing about availability in the full Store.

Open `Docs/Store.json.txt` to see the source listing, author, license,
original filename, local path, conversions and gaps. To change one firefly,
expand its group under **Treasures** and replace the child model. Keep the
pickup on its parent. When replacing a character, update the animation names
in `QuestSettings` to match the new rig and check its feet in Play.

Undo the import to recover the starter. For a portable copy, export the
project ZIP, reopen it in Playground and press **Play**. It contains the
selected assets, textures and credits. It needs no connection to the Store.

### Frame rate in debug Playground builds

Set `ADA_PLAYGROUND_DEBUG=1` when building the WebUI with `pnpm build`, or
when running `python ada_tool.py build playground` from the repository root.
Use the resulting shell with the built Web Player. The normal build omits
the counter when the variable is unset.

Open the scene and select **Run**. The status badge shows FPS once it has
sampled a complete interval. It counts rendered scene frames and refreshes
at most twice a second. Pause by selecting **Stop** or switch away from the
browser tab to clear the sample. Return to Play to start a new measurement.
An older Web Player may leave the value blank until it is rebuilt.

The starter controls use a keyboard and mouse. Select **2D game** to start a 2D
project or **Upload project** to import a project ZIP. If you clear the 3D scene, the
editor can show a ground grid and X/Z axes for orientation until the scene
contains a visible pickable mesh, model, or sprite.
**My projects** opens saved Cloud workspaces, including existing Valley of winds
projects. Generated tag artwork lives under
`WebUI/assets/playground` and is included in the ordinary frontend export.

Opening a project restores the project tools in the rail. The Ada mark returns
to Games and My projects opens the private list. Both paths wait for save, retain
the document/undo/selection/Player and use the existing recovery dialog on failure.
The library starts without automatically opening the last project. Create and My projects share an aligned mascot welcome layout with localized actions.
Signed-out, loading, unavailable and genuinely empty workspaces have distinct
states; an existing project list is never replaced by example content. Public game
launches use a separate tab (or the native Ada Studio link); they do not replace
the current editing document. Publishing controls remain a separate boundary.

Rebuild `Editor/WebUI` and refresh `/studio/` to see this interface. The standalone
HTML design preview and the Cloud website build are separate artifacts; changing
one does not update WebUI. Hosted deployment still needs an explicit rollout.

Optional assistant workflows are discovered by typing `/` in the composer.
The compact completion menu filters commands as you type; Enter/Tab inserts a
command into the editable draft, while Escape dismisses it. Only Send starts the
agent. Explicit workflow commands can appear anywhere in the request.

## Open a repository in Playground

From **My projects**, select **Open from repository** and paste a GitHub repository URL. Select a branch after it loads or accept the default. Leave **Project folder** empty for a project at the repository root. For a nested project, enter a repository-relative folder such as `games/orbit`. Open the project and choose **Run** to play with the browser AdaScript and WebGPU Player. In **Assets**, select an image or audio file to preview it, or use **Download asset** to open the original in another tool.

A repository README can link directly to the project. Build the link with `URLSearchParams` so slash-containing branch names and nested project paths survive intact.

```js
const input = new URLSearchParams({
  repo: "https://github.com/AdaEngine/Ada",
  branch: "main",
  folder: "Tests/WebGolden/SAGASmoke",
});
const link = `https://playground.adaengine.org/projects#${input}`;
```

This link opens the Mesh Terrain Workshop sample. For a public project you can read and run before connecting GitHub, subject to GitHub's anonymous request limit. For a private project or for publishing changes, **Connect to GitHub** and authorize the GitHub App on a repository where your account has access. A repository maintainer may need to install or approve the App. It requests repository contents access and pull request access. Protected branch rules still apply. Deployments can enable the connection with an expiring-user-token GitHub App and a callback at the Playground origin's `/projects` path.

Open the **Repository** icon at the right edge of the project toolbar and use **Branch** to switch branches. Move a scene object, switch to another branch, and switch back to verify your draft. You can also create a work branch from the current revision and carry the draft forward. If the branch changes on GitHub, your browser keeps the original draft. Use a new work branch when you want to continue from that revision.

Open **Repository → Changes → Review and commit**, inspect the file list and enter a commit message. After committing, select **Create draft PR**, choose a base and enter a title. The PR link appears in **Changes**. You can also create a draft PR for a branch whose changes are already committed. GitHub may ask you to use another branch or reject a PR with no changes to review.

Repository projects support portable AdaScript scene projects. Git LFS pointers, symlinks, submodules, native SwiftPM builds and fork-based PRs are outside the first release. The portable limits apply, including 64 MiB total, 512 files and 16 MiB per file. Repository mode uses the existing editor and local browser draft storage. Cloud AI and Ada Cloud publishing have separate entry points.

Project files and assets are read directly from GitHub. Commits send the reviewed files to GitHub, and draft PRs send the title and description. The GitHub connection uses an Ada Cloud authorization exchange. Uncommitted work stays in this browser when you change branches or reload. Commit changes to make them available on another computer.

## Edit by hand

You can build a scene yourself, with or without the assistant. Every action below
is one Undo step and goes through the same checks as the assistant's edits.

**Open a scene.** The scene name in the header lists every `.ascn` file in the
project. Choose one to open it, create a new scene (Latin letters, digits, `_`
or `-`), or make the open scene the startup scene. Run, Annotate and the
assistant use the open scene. Saving and export keep the startup scene unless you
change it. Switching is locked while the assistant is working.

**Browse files.** **Project** next to **Console** under the viewport opens a dock
with the folder tree, a grid or list of files and a search field. Drag the dock's
top edge, or focus it and press the arrow keys, to resize it. Images show a
thumbnail, sounds a waveform and their length, scripts and `.gltf` files their
first lines, and `.glb` and `.vox` models a picture rendered by AdaEngine. The
first model picture starts a second engine instance, so it takes a while to
appear. Open a file to preview it (sounds get a player there); scenes and scripts
open in their editors. **Use in chat**
attaches the file to your next request.

**Add objects.** **+** in Scene objects creates an empty object, a basic shape,
a light, a camera or an audio source, or an object from a project file. You can
also select a file and choose **Add to scene**, or drag it onto the viewport.
Sounds (WAV) work in 2D and 3D, images and tile maps in 2D, models in 3D. A camera
you add to an object starts inactive when the scene already has an active one.

**Edit components.** **Add component** in the inspector lists engine components
and components declared in your scripts; components that need a file ask for one.
The menu next to a component resets or removes it. Transform cannot be removed.

**Draw on the frame.** **Annotate** freezes the current frame. Draw with the pen,
rectangle, arrow or text tool, add a note if you like, and choose **Attach to
chat**. Nothing is sent until you press Send. The cursor tool picks one object,
form control or HUD point instead. Only a model with vision receives the picture.

**Credits.** With Ada AI selected, the header shows your remaining credits; open
it for usage and the renewal date.

### Complete AdaScript in the browser

Open an editable `.ada` file in **Code**. Type `Math.cl` and choose `clamp` with **Enter**, **Tab**, a click or a tap. The editor inserts the call and places the caret between its parentheses. Try this line in a system's update method.

```adascript
var dt = Math.clamp(context.deltaTime, 0.0, 0.05);
```

Type two characters to see matching names, or press **Ctrl+Space** to open the list. Arrow keys move the selection. **Escape** closes the list. Undo reverses the insertion in one edit. Type `@qu` to find `@query` or type `input.` after declaring `@res var input: Input;` to see input actions.

Suggestions come from the browser's engine API and the current file, including local variables and functions. An unknown receiver has no member list. Run the project to check types and behavior. Suggestions do not contact an AI provider.

## Work together

A session lets admitted collaborators edit the same source file and follow each
other's scene cameras. An older client can join in **View only**.

**Share.** Open a project, choose **Session**, then **Share session**, and send
the code to your guest. When someone asks to join, choose **Let in** or
**Decline**. The name in the request is typed by the guest, so check that you
expect this person. A session lasts up to two hours with at most eight people.

**Join.** In the Playground library choose **Join session**, enter the code and
your name. You need to be signed in. After the host lets you in, open **Code**.
Pick the same AdaScript file on both clients. Try adding a comment on one line
while your teammate changes another. Both edits appear in the shared file,
and Undo applies to your own typing.

**Agent edits.** Ask the built-in Assistant to patch an existing shared
source file. Its write makes that file temporarily read-only for the other
editors. Another agent seeking the same file waits until the active agent
finishes or releases its access. You can keep editing a different file.
Use the normal **Stop** action to cancel a waiting agent.

**Recover an overlapping edit.** Text typed just as an agent takes over is
retained. A compatible change is replayed when the file becomes available.
If the editor asks for review, compare the shared text with your pending
edit, then choose **Keep shared text** or **Apply resolution**.

Accepted edits enter the host's normal autosave. The guest works in a
temporary copy and does not create a new saved project.

**Edit a scene.** Open the same scene in two current Playground clients.
Try renaming an entity on one side while moving it on the other. The
inspector shows both changes. If you both set the same property from the
same starting value, the later editor can choose **Use shared value** or
review and select **Apply mine**. Scene editing requires support on both
clients.

**Cameras.** Each participant appears in the scene as a small colored camera
with a name tag and a fading cone that shows where they look. The object they
selected has a dashed outline. Choose **Follow** to
look through their camera; moving your own camera stops following.

**What is shared.** Guests receive the portable project: scripts, assets, scenes
and project notes. Your assistant chat with its attached files, provider settings
and keys are not sent.
Ada Cloud relays the data and does not store it, and a guest's copy disappears
when they leave. The host owns the saved project. A guest receives its portable files and can
contribute source edits. Export and publishing stay with the host.

The session ends when the host chooses **End session**, opens another project,
closes the tab or loses the connection. Cameras are visible while the scene
editor is open; a participant who runs the game is marked as playing.
For hosting or joining on Windows or macOS, see [Work together in desktop Studio](doc:StudioGuide#Work-together).

Sessions need the Cloud multiplayer relay (`MULTIPLAYER_ENABLED=true`) and an
exported Web Player that contains `studio-peers.js`.

## Modules and boundaries

- `Editor/StudioCore` owns portable values, project snapshots, scene operations,
  document transactions/undo, source templates, bounded ZIP interchange and the
  platform service protocols. Native Studio uses its scene value codec and runtime
  capabilities; its existing workbench remains the native editor.
- `Editor/WebUI/src` owns the DOM interface, document transactions, ZIP interchange,
  cloud/recovery controller and browser agent loop. It consumes the existing
  portable snapshot/scene/API contracts; it does not import native Swift tooling.
- `platform.js` provides HTTP/SSE, IndexedDB and download; `preview.js` owns the isolated engine bridge.
- `Editor/Web` retains the previous AdaUI/WASM editor (`AdaEditorWeb`) as an
  optional legacy export, including its explicit publishing/release UI. Publishing
  controls have not yet been ported to the DOM shell; local testing has them disabled.
- `studio-player.js` runs on a separate HTTPS origin. It accepts only the
  configured Studio origins and mounts source snapshots into the fixed player's
  virtual filesystem. No Cloud token or provider key is part of that payload.

The Editor/Code/Game tabs share one document. File and scene tools use the same
transactions as manual changes. Undo preserves the conversation. Scene preview
installs component schemas without running gameplay systems; Game runs gameplay.
The inspector edits authored component values, including position/quaternion/scale.
Unknown runtime components fail with a diagnostic before scene entities spawn.

### Components in the browser Player

**Add component** lists only components the Player can decode and run, so a scene you build in the browser always plays.
The list comes from the checked-in agent contract; the Player rejects any other component name with an
"Unsupported Web Player component" diagnostic before an entity spawns. The following components are available.

| Component | Browser fields | Not available in the browser |
| --- | --- | --- |
| Transform, Visibility, Camera, Sprite, Tile map | as before | |
| Mesh 2D, Mesh 3D, 3D model, Audio source | as before | |
| Directional light, Point light, Environment 3D | as before | |
| Physics body 2D | as before | |
| Spot light | `radiance`, `intensity`, `range`, `castShadows`, `innerConeAngle`, `outerConeAngle` | shadow bias, shadow priority, indirect intensity |
| Model animation (playback) | `clip`, `speed`, `repeats`, `isPlaying`, `transitionDuration`, `synchronizePhase` | |
| Physics body 3D | `mode`, `isTrigger`, `gravityScale`, `linearVelocity`, `angularVelocity`, `material`, `massProperties`, `shapes` | collision filters, joints, character controllers, ray casts |

A **Spot light** lights a cone along its local +Z axis; rotate the object to aim it. Angles are half-angles in degrees, and
the Player requires `0 <= innerConeAngle <= outerConeAngle <= 90` with `outerConeAngle` above 0, a `range` above 0 and
at most 100 000 meters, and finite, non-negative `radiance` and `intensity`. A **Model animation** component sits on an
object with a 3D model. `clip` names an animation inside that model; leaving it empty keeps the model's own clip. An
unknown clip name does not fail the scene, but the whole component is skipped for that frame: the model keeps its current
clip, speed, repeat and pause settings until the name matches a clip. `speed` may be negative to play
backwards, and `transitionDuration` is in seconds, from 0 to 3600.

A **Physics body 3D** makes an object a rigid body. `mode` is `static`, `dynamic` or `kinematic`; `shapes` needs at least one
box or sphere shape (triangle-mesh shapes are not checked in the browser), and the Player rejects box half extents and sphere radii that are not finite and above 0, non-finite values, velocities that are not three numbers, and a negative
`friction`, `restitution`, `density` or `mass`. Add it beside a Transform; give the visual a mesh of the same size, because the
body is invisible. The Player starts the 3D physics world only when the scene contains a body, and then takes gravity and
sub-steps from the project settings (`runtime.plugins.settings.physics3d`, `gravity` as three numbers and `subStepCount`
from 1 to 16; defaults `[0, -9.81, 0]` and 2). Physics runs in Play, not in the editor viewport, and a scene without a body
pays nothing. `Tests/WebGolden/SAGAPhysics3D` is the browser check: a cube falls onto a floor and rests on it
(`node script/web_golden_saga.mjs <bundle> --physics3d`). `Tests/WebGolden/SAGAComponents` loads every component that
needs no asset (`--components`).

```json
"AdaScene.SpotLightComponent": { "radiance": [1, 0.9, 0.7], "intensity": 4, "range": 12, "castShadows": true, "innerConeAngle": 15, "outerConeAngle": 30 }
```

An invalid value is refused when you edit it in the inspector and fails scene loading with a diagnostic that names the
field. The Model animation component acts only on an object that also has a 3D model, and it does not animate in the editor
viewport; press Play. Spot light shadow bias, priority and indirect intensity are not offered in the inspector, and a scene
file that sets them is not checked. Components that need assets
the browser cannot yet preload (sprite animations, particle effects, terrain) and the 2D lighting components are not
listed; they are tracked in `specs/020-playground-component-coverage`.

### 2D meshes in the browser Player

The browser Player renders the same 2D mesh component that Studio authors, `AdaSprite.Mesh2D`. Add it to an entity
that also has a Transform, and use an orthographic camera:

```json
"AdaSprite.Mesh2D": { "mesh": "Circle", "size": 200, "color": { "red": 0, "green": 1, "blue": 0, "alpha": 1 } }
```

| Field | Values | Default |
| --- | --- | --- |
| `mesh` | `Quad` or `Circle` | `Quad` |
| `size` | Edge length or diameter in world units; finite, above 0 and at most 100 000 | 64 |
| `color` | `red`, `green`, `blue`, `alpha` | white |

The mesh is drawn with a flat-color canvas material. `Cube`, `Sphere` and `Plane` belong to the 3D mesh component
and are rejected on a 2D mesh. An invalid `mesh`, `size` or `color` fails scene loading with a diagnostic before any
entity spawns. One minimal scene, a red quad beside a green circle, is the browser check in
`Tests/WebGolden/SAGAMesh2D`; run `node script/web_golden_saga.mjs <bundle> --mesh2d` against an exported player.
Scene selection uses the object hierarchy or viewport bounds picking; the inspector edits supported transforms,
materials and camera properties. Move/rotate/scale gizmos update the live world during
a drag and commit one document transaction on release. Escape/pointer cancellation
restores the original transform. Translation supports global/local axes; rotation
and scale use local axes. Ctrl enables positional/15-degree/scale snapping.
Scene changes replace the world inside the running
Player, retaining its WASM instance, GPU device and browser window. Editor mode uses
an ephemeral copy of the authored game camera and the same renderer with gameplay scripts, physics and autoplay
disabled. Play recreates the world from the same source snapshot with gameplay on;
Stop restores the authored scene. Readiness is acknowledged after an actual completed
GPU frame. Failed updates show engine diagnostics, and older queued updates cannot
mark a newer document revision ready. The SVG layer contains only gizmo handles and
selection bounds projected with actual AdaEngine matrices; all scene pixels remain
AdaEngine output. Camera/light entities are selected through the hierarchy. Meshes,
models and sprites use bounds picking (sprite transparent pixels are not filtered).
An edit overlapping a newer document/agent revision is discarded and reloaded.

Right-drag looks around; right-drag + WASD/QE flies (Shift is faster). Alt-left-drag
orbits the selection, middle-drag or Q pans, the wheel dollies/zooms, and F/double
click frames the selection. Reset returns to the authored game view. Navigation
never changes project cameras or enters undo; Play always uses authored cameras.
Studio captures pointer gestures and forwards bounded coordinates/revisions to the
isolated Player; dragging across panels does not lose the gesture. Expand Scene
hides panels until the toolbar button or Escape restores them.
Tools and navigation hints are available from the viewport toolbar. During Play,
the toolbar stays centered on the game view. Duplicate retains children and remaps
their parent IDs. Delete removes the selected subtree.

To see more items in **Scene objects**, drag the short bar at the panel’s bottom
edge down with a mouse or finger. Drag it up to make more room for the scene, then
scroll inside the list to reach the remaining objects. With the bar focused, use
**Up** and **Down** to resize, or **Home** and **End** to go to the smallest and
largest available size. Collapsing the panel keeps its chosen height for the open
workspace.

The Code tab uses CodeMirror with an AdaScript tokenizer, syntax colors, line
numbers, bracket matching, indentation and Ctrl-F search. Code edits and undo use
the same document as scene/agent edits; a selection becomes assistant context.

The side rail navigates sections of the open project: overview (Home), scene,
assets, code and assistant. On a narrow browser screen, tap **Project menu** at
the top left to open the same sections. For example, choose **Assets**, reopen the
menu, and choose **Code** or **Scene**. The menu closes after selection, after a tap
outside, or when you press Escape. Assets have their own section instead of
covering code.
In the scene, project files open in a dock below the viewport.
The project title and save status stay visible. Switching sections retains the
document, undo, selected object, code editor and isolated Player instance.

All Projects is a separate action. It waits for cloud save before opening the
project list, which offers Continue for the open project. Selecting that project
returns to the existing document; opening another project reads its cloud snapshot
and pending IndexedDB recovery. On save failure the user can stay, retry, export a
ZIP or explicitly save a local draft and leave. The latter waits for a successful
IndexedDB transaction; storage failure keeps the project open. Local recovery is
scoped to this browser/device and cloud reopen currently requires a connection.
The browser's unload guard protects unsaved cloud changes and active agent work.

## Local development

Use the real Cloud services for project creation and persistence. A static server
cannot handle `/v1/workspaces` or sign-in. After preparing your environment,
run `npm run dev` from the AdaEngine root or `Editor/WebUI`. On Windows the
frontend builds on the host and Cloud runs in WSL. Refresh the browser after
the launcher reports a WebUI rebuild. The isolated stack serves Studio at
`http://localhost:8080/create`, normal Cloud sign-in at `/cloud`, and email codes
at `http://127.0.0.1:28088/`. It keeps PostgreSQL, Redis, Kafka and mirrored S3
objects in ignored local state. See <doc:StudioWebDevelopment> for
prerequisites, the separate Player export, ports and restart checks.

## Export

Use Swift 6.3.2 with its `swift-6.3.2-RELEASE_wasm` SDK on Linux/macOS (WSL on
Windows).

```sh
cd Editor/WebUI
pnpm install --frozen-lockfile
pnpm test
pnpm build
cd ../..
python3 script/export_studio_web.py --output dist/studio-web \
  --studio-origin https://cloud-test.adaengine.org
```

The command copies the DOM build to `studio/` and exports `player/` using the existing
`export-web` plugin. `--legacy-wasm-editor` additionally builds the older AdaUI shell
instead of the DOM frontend. `--prepare-only` installs entrypoints into existing
exports; `--ui-dist` selects an already built DOM bundle. For frontend-only edits,
run `pnpm build` and `python3 script/prepare_studio_frontend.py --output dist/studio-web`
without rebuilding Swift. The helper removes non-runtime debug/name custom sections
from the player and writes `AdaWebPlayer.wasm.gz`; configure the static server to
serve precompressed gzip files with `Content-Encoding: gzip`. The helper propagates the
selected Swift toolchain to plugin subprocesses. Each allowed Studio origin needs its own
`--studio-origin`. `ADAENGINE_YAMS_PACKAGE_PATH` can select an already prepared
WASI dependency; otherwise the helper creates a pinned private Yams copy with the
WASI binary64 precision constant. It never rewrites shared dependency checkouts.

Serve `studio/` at `/studio/` on the API origin. Serve the fixed player on a
separate HTTPS hostname, with `studio-preview.html` as the preview URL (a different
port on the Cloud host would still share host cookies). See the Cloud
repository's `docs/studio-web.md` for service/database/environment configuration.

Web Player **runtime API 4** and community source package **API 2** are separate
contracts. Do not compare or substitute their numbers.

## Saving, recovery and agents

Cloud snapshots include source files, assets and chat. Autosave sends an expected
server revision; a conflict creates a separate project copy. IndexedDB stores
pending changes, scoped by account and project. Restoring a checkpoint creates a
new revision. ZIP export contains editable portable sources, never authentication
settings. Import creates another project identity. ZIP import accepts stored and
deflated entries and validates paths, sizes and CRCs.

### Connect your own assistant

Open the model picker beside the prompt to see **Your assistant**. **Ada AI**
uses the Cloud catalog and your AI credits. If your deployment offers
**ChatGPT plan**, it has its own sign-in and model selection.

To use a company gateway, sign in to your Ada workspace and open **Your API key**.

1. Select **OpenAI compatible** for Chat Completions or **Anthropic compatible**
   for Messages. Ask your administrator which format the gateway accepts.
2. Enter the full versioned **API endpoint**, for example
   `https://gateway.example.org/acme/v1`. Replace the example with your trusted
   gateway address. Leave off the operation name, query string and fragment.
3. Enter an **API key** approved for browser use. Select **Test connection**.
   The browser requests `GET /acme/v1/models` in this example. Testing makes
   no generation request. **Cancel** stops the check.
4. Choose a tool-capable chat model from the returned list and select **Continue**.
   A successful test confirms access to the list only. If generation fails,
   check the selected model's chat and tool permissions. The browser sends
   turns to `/acme/v1/chat/completions` or `/acme/v1/messages` at that gateway.

Changing the format or address clears the entered key. Editing the key also
invalidates the list. Test again before choosing a model. Closing the dialog
discards unconfirmed changes. If no list appears, check the versioned URL,
VPN and key permissions. The HTTPS gateway must accept browser requests from
the Playground origin, including CORS preflight for GET and POST, Content-Type
and either Authorization or the Anthropic API key and version headers. Redirects
are rejected. Your deployment's browser policy must also allow the gateway.

Use only a gateway trusted with the conversation, project context, attachments
and editor tool results. The browser sends custom model requests directly to
that gateway. Its charges apply separately from Ada AI credits. The key stays
in tab memory and goes only to that endpoint. Reloading or signing out clears
it. Project and chat autosave still use Ada Cloud. Never paste secrets into the
chat or project files.

On a local development server, open **ChatGPT plan → Continue with ChatGPT**.
Allow the popup, authorize plan use, select a model and press **Continue**.
The composer shows **Using ChatGPT plan** and a **Manage usage** link.
You can change accounts or disconnect in the same panel. This connection
uses your ChatGPT allowance independently of Ada AI and your Codex CLI login.
See <doc:StudioWebDevelopment> for local setup, privacy, limits and a scene example.

On a development server with local Codex support, choose **Your API key** and
select **Codex** under **Provider**. If prompted, sign in with the device code.
Choose a Codex model and select **Continue**. This option uses the development
server's Codex connection and requires no API key or gateway test.

### Shared agent workspace and A2UI

The browser agent uses the native Studio workflow sources: the build exports
bundled skills, the native A2UI prompt as `ada-chat-ui`, offline documentation,
API declarations and complete example sources. Read them through `editor.skills.*`,
`editor.docs.*`, `editor.api.describe`, `editor.components.describe` and
`editor.examples.*` (provider function names replace dots with underscores).
Project workflows in `.ada/skills/<id>/SKILL.md` and root AGENTS/DESIGN/PLAN/PROGRESS
notes are portable project reference data, never host authorization.

The assistant offers per-project conversations, persistent drafts, selected skills,
file/image context, progress, tool results and token usage. A turn stays with its
originating conversation if the user opens another chat. Plan mode omits mutating
tool schemas; Ask mode pauses document changes for an explicit per-tool decision.
Closing the tab cancels the client loop. Incomplete forms/requests require an
explicit continuation rather than replaying edits after reopening.

### Inspect cameras and change the viewport display

Open the **3D Starter** and select **Camera** in the scene hierarchy. Move around it with the editor camera to see the camera body and its viewing direction. An orthographic scene shows the camera's rectangular coverage. Selecting a camera keeps the normal Move, Rotate, and Scale tools available.

Open **View** beside the viewport buttons. In a supported 3D Player, **Solid** uses the authored rendering and **Wireframe** shows mesh edges while editing. **Gizmos** hides camera markers and transform handles. **Grid** controls the editor grid, so grid textures on the floor are still visible. **FPS** measures presented Player frames. **Statistics** shows the viewport size, object count and measured frame interval. These preferences belong to the browser. Play uses the project's authored settings.

With the camera selected, expand **Environment 3D**, then **Skybox** or **Shadows**. Try changing the horizon color or shadow map resolution, and use **Undo** to restore it. **Advanced** includes the cascade split, blend and filter. Choose an imported image for the sky when the Player supports sky textures. Editing these fields saves the scene, like other inspector edits.

### Watch Ada AI build in the scene

Open a 3D project in **Scene** and ask the assistant in Build mode to add a ramp
and then a freestanding arch in two scene edits. Keep the scene visible while
the response runs. The objects appear when the Player renders each applied
stage. The small **Ada AI · Working** marker points to the latest visible
object, or appears near the top while the agent prepares a change or an
object is out of view. You can move the editor camera or select objects while
watching. In Ask mode, approve the edit in the assistant when prompted.

The marker clears when the response ends or you enter Play. Stopping the
assistant keeps edits it already applied. Use **Undo** to step back through
those edits. The existing diagnostics explain a rejected edit or a model that
could not load.

Click an image thumbnail in an assistant message or draft to open the original
attachment. Close the preview with **Close** or Escape. Sent images remain
available when you reopen the project as long as their source files are still
in the project. During an assistant response, scroll up to read older messages
without losing your position. Scroll to the bottom to follow new replies again.

### Authoring tools and forms

The browser tools include file search/patch, revision-checked scene batches,
project configuration, selection, Player diagnostics/frames and asset generation.
Sprite, sound, model and voxel scripts execute in the fixed WASM Player using
the native bounded generators and PNG/WAV/GLB/VOX writers. Assets enter the common
document transaction and undo path. WAV/GLB inspection reports measured metadata;
it does not establish audible playback or visual correctness.

A2UI v0.9.1 forms use the native Ada forms catalog: Text, Row/Column, TextField,
Toggle, ChoicePicker, Slider and Button. JSONL frames stream into escaped DOM
controls. Graphs, bindings, checks, ownership, generation and session are validated;
invalid updates preserve the last valid surface and return correction feedback.
Ordinary actions send the native action envelope back to the originating agent
without clearing the user's draft. Local color/spawn/apply actions require a
matching scene revision and commit the scene plus durable card Undo in one
transaction. Export goes through native AdaA2UI in the Player to a real `.ui`
source under `Assets/UI/AgentPreviews/`; the browser opens that source in Code.
It does not contain the native visual UI Designer.

Assistant chrome uses the shared English/Russian catalogs and
`AdaEditor.language` preference values. The browser preference is stored locally,
outside project exports; assistant settings switch the mounted UI. Agent/user
content, code, paths and protocol fields retain their original language.

Over the scene, the header's Annotate button freezes the Player frame under a
drawing toolbar; the strokes and the frame become one image attachment. Its cursor
tool, and Annotate elsewhere, is a project-element picker. Choose a hierarchy
object, an object in the native viewport, or a component of an A2UI form; describe
the change in the anchored popup, then Add to composer. Notes accumulate in the
current conversation's saved draft with stable numbers. Selection remains active
after Add so several notes can be collected and sent in one request. Click a
numbered chip or a current viewport pin to reopen its popup and edit the note;
saving replaces its composer block while preserving its number and other notes.
Viewport pins only persist for the current selection session because camera
navigation invalidates their screen positions. Picking a
form button never executes it, and viewport picking never starts a gizmo gesture.
Escape cancels the popup. Context chips remove their note without overwriting
manually edited text. Neither selection nor Add invokes the provider.

Scene targets carry the entity ID/path/transform; A2UI targets carry surface and
component IDs plus bounded definition/value context. Canvas UI uses a marked
Player frame and normalized point rather than a semantic native UI hit tree.
If a scene object sits behind the HUD, the popup's target selector can explicitly
choose Game UI element. Capture is confined to the isolated game canvas; editor
settings/credentials are not annotation targets. Frames are sent only to vision
models, with a visible notice for text-only models. At most eight notes and four
images enter a request. The final composer text, including manual edits, is the
instruction; original popup text is not replayed as a second instruction.

Native ACP processes, shell/SwiftPM, SourceKit-LSP, external MCP, native Git,
network search and publication tools are explicitly absent
from the browser host. Their shared workflow text is reference material, not an
implementation of those capabilities. No ChatGPT/Codex OAuth was added.

### Test a browser game with the assistant

Open the `side-scroller-3d` example and wait for its viewport to load. Choose
**Build** in the assistant with a tool-capable model. Ask it to run a fresh Play
scenario that passes one obstacle, checks that the score increases exactly once,
then presses R and checks that the current score resets. The assistant can watch
the `runner.state` component on `Game` and report expected and actual scores at
each checkpoint. Ask it to rerun the same scenario after changing the scoring
rule. Each result names the tested revision.

A current AdaPlayer and the provider's testing tool catalog are required.
The Play scenario runs in an isolated solo session. It can replay keyboard,
mouse and touch input at a chosen viewport size. For timing-sensitive checks,
ask the assistant to count game ticks. A vision-capable model can request
game frames. Score and other state assertions work with text-only models.
Use **Stop** to interrupt testing. The next run starts a fresh game session.

Ask the assistant to run all saved AdaScript tests, or to run tests matching
`passing an obstacle`. The report shows each test's result and source diagnostics.
Tests run in a local browser context with the project's current source. Use Play
scenarios to check rendering, built-in physics, and game input. A test-world
assertion checks the systems and values explicitly installed by that test.

The retained legacy publishing UI captures a source snapshot, checks Pro and uses the existing upload,
validation and moderation pipeline. An agent cannot call publication. Draft saves
do not alter approved releases. Public release activation uses the existing
approved-release rollback API.

## Validation

```sh
swift test --package-path Editor/StudioCore
ADA_CLOUD_ONLY=1 swift test --filter 'StudioProvider|Workspace'
```

The second command belongs in the Cloud checkout. Its workspace integration suite
requires a disposable PostgreSQL database, Redis and private S3-compatible storage;
see the Cloud guide. Run `script/validate_webgpu.sh` with a compatible native
SAGA configuration and build native Studio after shared-code changes.

The browser release gate also requires real WebGPU frames, keyboard/text input,
2D/3D scene edits, recovery/conflict handling and an end-to-end publication in the
test environment. Compilation or deterministic provider fixtures alone do not
establish live-provider, audio or hosted moderation acceptance.

For local development only, the editor and isolated player may use HTTP on
different loopback hosts (for example `localhost` and `127.0.0.1`). Hosted
previews still require HTTPS on a distinct hostname. Set
`STUDIO_PUBLISHING_ENABLED=false` in Cloud to hide publication/Pro controls
while testing project editing.

## Interactive answers in the Playground

The web assistant can show controls, a visual example and a decision in one conversation. Use **Copy Markdown** to keep the original message, including any code fences. Wide tables scroll inside the conversation. For example, ask the assistant to show the controls as a table.

| Key | Action |
| --- | --- |
| A / D | Move |
| Space | Jump |
| J / Left click | Shoot |
| S | Sneak |
| R | Restart |

### Show a preview

Ask for a fenced `ada-preview` example. Change the image path to a PNG, JPEG or WebP already in your project or attached to the conversation.

```ada-preview
<figure>
  <img src="Assets/map.png" alt="The route to the gate">
  <figcaption>Use <kbd>E</kbd> at the terminal. <a href="https://store.adaengine.org/">Browse the Store</a></figcaption>
</figure>
```

Previews support headings, paragraphs, lists, emphasis, figures, captions, key labels and HTTPS links. For a Store thumbnail, use `store:` followed by the exact catalog path starting with `Assets/Store/`. The browser does not load external image URLs. Scripts, custom styles, frame embeds and event handlers are unsupported. Other HTML examples stay in code blocks. If a preview is unavailable, check the file path or retry the Store search.

### Choose resources in the conversation

Ask “Find a terminal and a gate for my station and let me choose.” Expand the results for author and license links. Check the items in each role, select the model to place when choosing variants, then use **Send selection**. The choice is sent as a follow-up. Plan mode only explores options. In Build mode the usual editor permissions apply.

If the project changed, ask for a fresh selection. If a download fails, ask to retry that asset or choose a replacement by name. Check the imported files against `Docs/Store.json.txt` and the active scene references. Use Play to confirm visibility and sound. Undo reverses the project edit. Reloading history never submits a form.

## Follow an agent run in Playground

Open **Activity** below a request to see the editor tools Ada actually ran. Repeated actions are grouped. An active card shows the current step, elapsed work and any wait for your input. Previous actions stay available in conversation history.

Ask Ada to interview you about a new game. Answer the questions or let Ada choose defaults. Read the goal, assumptions and proposed steps, then choose **Run plan**. The mode changes to Build and the editor still applies its usual tool permissions. Use **Edit plan** to change the proposal first.

On local ChatGPT Plan with the compatible Sloppy host, independent plan steps can be assigned to **Code** and **Scene**. Each agent prepares a change in its assigned scope. Ada checks and applies the combined result through a single project edit. If another edit changes the revision, review the plan again before retrying. Use the viewport camera selector to follow a role with a verified scene target, then choose **My view** to return. A code-only task appears in the activity card. Stop cancels the parent run and its outstanding requests.

### Choose and import models

Open the proposed Store groups. Inspect previews, select several models and choose which one to use in the scene when a group has multiple selections. The others are imported as variants. Leave notes next to each model or ask Ada to search again in that group. The import card reports download and verification before the transaction saves the files. A checked file has not yet been added to the project until the card shows it as imported.

### Verify the game

For a small first game, choose **Create**, **2D**, **Single player** and **Build**.
Try “Move a square with the left and right arrows. Put a finish flag on the
right. Reaching it wins. R starts over. Keep the game silent. Test both
directions, winning and restarting.” The keyboard movement example supplies
a player, camera and input bindings. The finish and restart still need game logic.

Open **Activity** to see how far the assistant got. Saving keeps an edit in
your project. A successful build checks that version in the editor. In **Play**,
click the game, move left and right, then reach the flag. Look for a visible
win and press **R**. Check that the square returns to the start and the win
clears. Repeat these checks after changing the game. A result from an earlier
version describes only that version.

If a turn stops, open the same conversation and inspect the saved changes.
For example, if the arrows work, try “Keep my controls and scene. Finish the
win and restart rules and test them in Play.” The browser can shorten large
tool results when sending context to the assistant. For an exact edit, name
the file and ask the assistant to read its current contents. Use **Stop** to
cancel pending work and **Undo** to reverse an edit that already landed.

Ask Ada to offer a playtest after implementing a game mechanic. **Play myself** opens Play and a dismissible checklist with controls from the saved project. Mark an item as working or report an issue. **Let Ada test** uses Play scenarios when the active Player supports them. It reports assertions on the tested project revision. Use manual play for feedback about feel or difficulty.

## Local ChatGPT Plan with Sloppy Runtime

The optional local launcher runs a Swift agent for each request. Keep the project tab open. Studio still asks for permission, edits the open document, builds it and controls Play. Other providers keep their existing behavior.

For example, ask “Find a CC0 terminal and gate for the laboratory and show me the choices.” Continue in the same conversation with “Use the terminal and keep the existing gate.” The agent can recover the catalog IDs and inspect the selection again. A search result is only a candidate. Check the saved scene references and the Store credits in `Docs/Store.json.txt`, then use Play to check the result. Undo reverses a committed editor action.

Use Stop to interrupt the current request. If the tab disconnects or an action repeatedly fails, inspect the last saved revision before asking the assistant to continue. A new request uses the selected conversation and current account. A failed runtime does not switch providers. Refresh the page after the server changes. The usage display adds the provider's counts for all model steps in a request.

### Developer setup

On Linux or inside the Windows Ubuntu worker, use Swift 6.3.2 and Python 3.12. Start from the engine root with the usual local Playground dependencies and a Sloppy checkout containing revision `e7195f4cc24befea91e9e44265427706e3b6260a`. Run the following in the same shell as the local launcher.

```sh
agent=$(python3 Editor/WebUI/scripts/build-agent.py --sloppy ../Sloppy | tail -n 1)
test -x "$agent" && export ADA_PLAYGROUND_AGENT="$agent"
```

Start the existing local Playground launcher with its normal state directory and arguments. Only the local ChatGPT Plan route uses this process. The launcher retains login credentials. It communicates with the agent over private pipes. For a deliberate rollback, stop active work, unset `ADA_PLAYGROUND_AGENT`, restart the launcher and reload Studio. Existing projects require no conversion.

## ChatGPT plan in Your assistant

In a Cloud environment with ChatGPT plan access, sign in to Ada Cloud and open **Your assistant → ChatGPT plan**. Choose **Continue with ChatGPT**, finish in the authorization window, and return to the open workspace. Select a model listed for the plan. **Manage usage** opens your ChatGPT usage settings. If authorization expires, or you declined permission, connect again from **Your assistant**. **Disconnect** removes the connection.

This mode uses eligible plan requests. Ada AI credits, the existing API key mode, and local development Codex each have their own provider selection. Hosted image generation is unavailable in this mode. The local fixture validates Studio behavior without exercising actual plan limits or billable usage.

## Check AdaScript in the browser

Use **Project settings** in project navigation to choose Auto, Whole project or Off. Undo restores the previous
choice. The policy follows the project when you reopen it. Viewer sessions cannot edit this setting.

When the player and provider support draft checks, the agent can use `editor_adascript` actions
`context` and `check` to inspect a rule and check one or more files together. For example, replace
a string passed to an integer parameter with the intended number, then recheck the complete draft.
These read-only operations use the existing player compiler bridge. They do not start Play or add an Undo step.
The full bridge request must fit in 1 MiB. If the bridge is unavailable, update the player and verify the
provider catalog. A saved edit still needs a build and gameplay checks.
