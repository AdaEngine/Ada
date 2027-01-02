# Ada Studio guide

Open **Tools** beside **Build** to use the [Audio Mixer](doc:StudioAudioMixer),
[Shader Editor](doc:StudioShaderEditor) or [Terrain](doc:StudioTerrain) in the lower dock.

Create a project, edit its scenes and run your game on desktop or in the browser.

On Windows, see <doc:StudioCLI#Install-Ada-Studio-with-Windows-Setup> to install or update Ada Studio with Setup.

On desktop, [Playtest a game](doc:StudioPlaytesting) shows how to use Stats,
pause, change game speed, and inspect live objects.

On iPhone and Android, [edit a game on your phone](doc:StudioMobileWorkspace) to work with scenes, files, Ada AI and Play.

## Open or create a project

On the desktop welcome screen, open **Projects** and search **Recent Projects**
by name or folder path. When two projects share a name, check the path under
each one. If you moved a project, choose **Open Existing Package** and select
its new folder or `.adaproject` package. You can also use **File > Open Project**.

Choose **Create new project** to start from scratch, or open **Templates**
and select a project type. AdaScript projects use `.ada` source files.
Projects with native Swift code also use Swift Package Manager. Enter a
name and choose the parent folder with **Browse…**. Select **Create Project**
to create the project inside that folder.

To try a sample, open **Samples** and search by title or tag. Select a result
to read its description, then choose **Download example** and pick a folder.
Studio opens an editable copy there.

In the browser, [Ada Studio Web](doc:StudioWeb) explains how to walk, run, and customize the Playground 3D starter, and how to watch Ada AI edit your level.

On macOS, project windows open maximized within the display's usable area.

In the browser, [Open a repository in Playground](doc:StudioWeb#Open-a-repository-in-Playground) explains how to run an AdaScript project, switch branches and open a draft pull request.

## Explore and edit

See [Edit numeric fields](doc:StudioNumericFields) for precise keyboard entry and horizontal
adjustment in the Inspector and other Studio panels.

The Project Navigator shows project files. Select a source file to edit it, or a `.ascn` scene to open the scene viewport. Use the scene hierarchy to select entities and the Inspector to edit their components. Use **File > New File** to create files and **File > Import Assets** to bring assets into the project.

In desktop Studio, switch the Project Navigator to **Files** and expand **Dependencies**
to browse the AdaScript libraries used by your project. Select a source to read it in the code editor.
Use **Project > Project Dependencies** to install, update, or restore libraries.
[Install and browse an example library](https://docs.adaengine.org/adascripting/adascriptlibraries/#Browse-installed-sources).

On desktop, roll the mouse wheel over the code editor or a list to scroll it. You can also drag a visible scrollbar thumb to reach the start or end. In the code editor, dragging the thumb keeps the current caret and text selection. Source reference counts stay clickable while you scroll through the file.

The **Place meshes and add collision** section below covers 3D levels built from GLB assets.

In the editing viewport, use the eye icon in the hierarchy to hide or show
an object. Drag the object onto another group to move it there, then use
**Edit > Undo** or **Redo** to revisit the change. You can keep moving the
viewport camera during these edits. Adding and deleting objects and applying
Inspector changes also update the open scene. When a new model needs to load,
keep working in the viewport and look for the model when its resources are ready.

Use **Open Prefab Scene**, immediately to the left of the eye on a prefab
instance, to open its source scene. Try it on an instance named **Player** and
then on one called **Display Mannequin**. Each source opens in its own tab.
When a source is already open, the action switches to that tab and keeps its edits.

Open the context menu on an entity such as **Playground Floor** and choose
**Entity Color > Green**. Look for the dot beside the entity icon, then save
and reopen the scene to check that it stays. Use **Default** to clear it.
**Undo** and **Redo** apply to color changes. Marking a prefab instance colors
its row in the parent scene. Game rendering stays the same.

The native scene viewport uses a sun for directional light, a bulb for a point
light, a spotlight symbol for a spot light, a video camera for a camera, and a
speaker for an audio source. Open a scene with these entities and look for the
symbols in the viewport. The camera guide shows where the camera points.

Click the viewport to give it keyboard focus. Press **1** to select, **2** to
move, **3** to scale, or **4** to rotate. Hover over each tool to see its key.
Try selecting the camera and pressing **2** to show the thicker Move axes.
You can drag those axes to move along one direction.

Use **File > Save** to save the active document, or **File > Save All** to save all documents. The Code menu includes tab actions and editor font size controls.

On desktop, drag the divider beside the Project Navigator or Inspector to resize that panel. Drag the divider above the bottom dock to adjust its height. The pointer changes to a resize cursor near a divider. If you drag a panel closed, use its tool strip button to reopen it.

The project picker shows the current project. Use **Editor Mode** or **Agent Mode**
beside it to switch workspaces. In **Settings > General > Appearance**, choose
**Tree size > Large** to enlarge the text, icons, and rows in the Project
Navigator and scene hierarchy. **Larger sidebar icons** separately enlarges
the icons in both tool strips. Both settings apply immediately and are remembered
across projects and launches.

Open the ViewBuilder example and expand **Assets** and **Sources**. Compare the
blue folders and file symbols at both tree sizes. Open the AdaScript source to
see its preview and open the scene to check the hierarchy. Hover over the
viewport tools or move keyboard focus to a toolbar button to see its action and
any assigned shortcut. In Studio's menus, shortcuts appear to the right of their
commands. Right-click a file or entity to see its actions or focus its row
and press **Shift+F10**. In the hierarchy, **F2** renames the focused entity.

See the [Agent Interface guide](doc:StudioAgentInterface) for the conversation
layout, keyboard controls and [offline prompt dictation](doc:StudioAgentInterface#Dictate-a-prompt-offline)
with the optional TinyASR extension on Windows and Linux.
On iPad, [choose TinyASR or Apple Speech](doc:StudioAgentInterface#Dictate-on-iPad).
To download, publish or update a package, see
[Ada Asset Store in the terminal](doc:StudioCLI#Use-Ada-Asset-Store-from-the-terminal).

Set launch arguments and environment variables for a local ACP agent in [Agent Settings](doc:StudioAgentCatalog#ACP-connection-arguments-and-environment).

Above AdaScript and Swift declarations, the editor can show the number of source references. Select a count to view its locations and jump to a usage. See [Find references from the code editor](doc:StudioCodeReferenceCounts) for examples and Swift indexing behavior.

To place cards in the viewport, follow [World Space UI](doc:StudioUIScenes#Place-UI-in-a-3D-scene).

To connect a game button or text field to a script on the same entity, follow [UI Scene actions](doc:StudioUIScenes#Bind-a-Button-to-an-AdaScript-method).

## Work together

On Windows and macOS, a collaboration session lets people in Studio and
Playground work in the same AdaScript project. Use **Sign in** on the Studio
toolbar to open Ada Cloud authorization. After sign-in, the circular avatar
opens your AI credits, the agent, sharing, and account settings. Sign in on
each client. Sessions require a server with the multiplayer relay enabled.

1. Open a saved AdaScript project in desktop Studio. Open your avatar menu or
   the **Project** menu and choose **Share Session…**. In the session panel,
   select **Share session**. Use **Copy code** or **Copy link** to invite someone.
2. The guest chooses **Join a session** from the welcome screen or the session
   panel. A Studio invite link fills in the code. Enter a display name and
   choose **Join**.
3. Check who is asking to join and choose **Let in**. The guest supplied that
   name. The transfer starts after admission, and the guest sees its progress.
4. Open the same scene to see each other's cameras. Use **Follow** in the
   participant list or move your camera to stop following. Open a shared source
   file to type together. Older clients join in **View only**.

Try editing different lines of one AdaScript file. Accepted edits appear in
the host's workbench as unsaved changes until the host chooses **Save**.
If the host asks Ada AI to patch a shared source file, the file is temporarily
read-only for other editors while that write runs. Other open files are still
available. Studio keeps a guest's temporary copy until the guest leaves or
the session ends.

If a guest's edit needs review, compare **Shared text** with **Your edit**, then
choose **Keep shared text** or **Apply resolution**. If an edit made by the host
could not be applied, use **Copy pending text** above the code editor to recover it.

To end the session for everyone, the host chooses **End session**. To disconnect
one guest, use **Remove** beside their name.

Sessions carry portable project files through Ada Cloud without storing a
project copy there. Local run settings, assistant chats, attachments, provider
settings and build output are left out. A session supports eight people
including the host and lasts up to two hours. Projects can share up to 512 files
and 64 MiB total, with a 16 MiB limit per asset. If a Windows guest cannot receive
a deeply nested file, shorten the project paths and share the project again.

For browser guests and hosts, see [Work together in Playground](doc:StudioWeb#Work-together).

## Keep quick controls for a scene

Ask the agent for sliders, toggles, colours or lists for the values you adjust
often. They stay in the **Tweaks** tab and are saved with the project. See
[Tweaks](doc:StudioTweaks).

## Generate pixel art

Ask the Studio agent for a pixel sprite or a short animation. The
[pixel art guide](doc:StudioAgentPixelArt) covers palettes, saved AdaScript recipes,
animation sheets and GIF previews in the chat.

For provider-backed image generation and reference edits, see the
[image generation guide](doc:StudioMobileAgentTools#Images-and-game-resources).
For the ChatGPT plan connection, see [mobile Agent Providers](doc:StudioMobileAgentTools#ChatGPT-plan-connection)
and [Your assistant on the Web](doc:StudioWeb#ChatGPT-plan-in-Your-assistant).

## Asset Store

On Windows or macOS, choose **Project → Ada Asset Store** to open the marketplace in
the main editor group. You can switch to a file and return to the Store with your
search and selection. Use the tab's close button or **File → Close Editor Tab**
while the Store is selected to return to the previous document. Select the menu
item again whenever you want to open the Store.

Search the public catalog, choose a category, and sort the results. For a game idea,
ask [Ada AI to find assets by role](doc:StudioCloudAI#Find-assets-in-Ada-Studio).
Select a cover to see
the author, license, and other gallery images. Use **Download ZIP** to save the
package into a folder you choose. To inspect a model, extract the archive and use
**Preview local GLB** to open a compatible file. Tools with Studio plugin packages
can be added using **Install local plugin ZIP** and the usual project permissions.

On macOS, use **Install in Ada Studio** on an asset's Store page to see the
publisher and license and choose a destination. Ada asset bundles import into an
existing project. Studio Tool ZIPs install for the selected project, where you
can review the tool's permissions in **Project Settings → Studio Tools**.
Portable project templates create a new project in the location you choose.
Use **Download ZIP** on the Store to save the package. Studio also offers
**Save ZIP** if it cannot import the package.

The **External Asset Library** is an optional Studio plugin for Windows, macOS, and iPad.
Install its Ada Asset Store ZIP under **Project Settings → Studio Tools → Install Plugin ZIP**.
Use the same command to install a newer ZIP and review its access. API 3 packages run
their library rules from the installed script. See [Studio Tools](doc:StudioTools#Register-an-asset-gallery)
for the package format and source example.

On iPad, choose the same ZIP in Files. Review its access, enable it, and choose
**Open External Asset Library** from the Studio Tools sidebar. In the gallery, use
**Add GLB from Files**, drag to orbit, and pinch or use the zoom controls. **Import into project** places the
model under the project's Assets root. To let Ada AI search the library, enable
**Allow Ada AI to use this plugin** under Studio Tools for that project.

Add a listing link and give it a name. Filter the gallery by **Fab** or **Unity Asset Store**
and search by asset name. Select a card to see its details. In a narrow window,
use **Back to assets** to return to the grid.

For a Fab model, open the listing and get the asset through Fab. In the Fab launcher,
choose GLB and export it using **Custom (disk location)**, or download a GLB when it is available
on the listing. Use **Add local model** in the gallery to attach the self-contained GLB
(up to 32 MiB). The gallery generates a still thumbnail and lets you inspect the selected
model in 3D. Use **Import into project** to create a project asset that can be placed in a scene.
Expand **Local files** to replace the model, attach a PNG or JPEG cover, or remove the local copy.
For Fab, you can also choose **Select Fab export folder** and choose a GLB inside it.
**Remove local copy** clears the plugin's managed model and its generated preview. The original
file, the imported project asset and any separately attached cover are kept.

External Asset Library 4.0 opens on **Fab catalog**. Enter a model name and select
**Search** to list Fab models that offer glTF, with their thumbnails. Select a
result to see its details. **Sign in to Epic** opens Epic's sign-in page in your
browser. After signing in, copy the `authorizationCode` value that Epic shows,
paste it into **Epic authorization code**, and select **Complete sign-in**.
**Download GLB** downloads a model you own in Fab. **Pause download** keeps the
partial file, and **Resume download** continues it, even after reopening the
project. **Discard partial download** removes it. A completed download is checked
and saved to the library, where it opens in the 3D preview with
**Import into project**. If Fab reports that you do not own an asset, use
**Open in Fab** to acquire it, then download again. **Saved** shows the saved
library. **Sign out of Epic** removes the stored session.

For Unity Asset Store listings, obtain the package through Unity Package Manager. Where the
license permits, use Unity glTFast to export the selected model as glTF-Binary (.glb) and
attach it as a local model. See [Studio Tools](doc:StudioTools) for plugin installation
and [Ada AI](doc:StudioCloudAI) for enabling AI search of the saved library.

See [Native runtime extensions](doc:StudioNativeRuntimeExtensions) to install a
Windows x64, Linux x64 or Android arm64 game extension and call its API from AdaScript.

To write a plugin that calls a local model, opens a socket or starts a developer-selected
program, follow [Desktop system plugins](doc:StudioSystemPlugins). The guide includes
a source ZIP walkthrough and a C++ buffer example.

## Import and place a 3D model

To create and export a Blender model with Ada AI on Windows, see the
[Blender export example](doc:StudioAgent3DWorkflow#Export-from-Blender-on-Windows).

Use **File > Import Assets** or drop a `.glb`, `.gltf` or MagicaVoxel `.vox` into the project navigator.
Models open in a 3D preview with camera navigation, mesh/material/skin counts,
and a named animation picker with Play/Pause. Preview framing fits the model;
placing it in a scene preserves its original scale.

Open the destination `.ascn` scene, then open the model and choose
**Add to Scene…**. Select the destination from the open scenes. The new entity
stores a portable resource reference, so Save, reopening, duplicate and undo/redo
retain the model without copying imported nodes into the authored scene file.
The selected preview clip and playback setting become the entity's initial
animation settings.

Alternatively, add **Imported Model 3D** from the entity palette or add a
**Model 3D** component to an existing entity. In the Inspector, choose a project
model, enter a clip name shown in its preview, and set **Play animation** and
**Loop animation**. Imported nodes/materials are instantiated in both the scene
viewport and Play. Each placed model has its own animation player.

glTF imports with external buffers or textures are copied into a new model folder
with those dependencies. Keep dependencies beneath the source model's directory;
remote URLs and references escaping that directory are rejected. Missing files
fail the bundle import. Repeated imports create another bundle without replacing
the original. Imported materials are preserved. Imported meshes/rigs remain source
assets; editable animation clips are stored separately as described below.

## Place meshes and add collision

Open a 3D `.ascn` in native Ada Studio and choose **Meshes** in the viewport
toolbar. Import the static `.glb` files you want to use into project Assets.
Choose a file under **Model**, set **Placement** to **Individual**, and use
**Place** to click or tap the grid or a static surface. This works in an empty
scene without terrain. Use the scene tools to select, move, rotate, scale,
duplicate, or delete the resulting model entity.

Use an instance group for repeated decoration such as rocks. Place copies on
the grid, or use **Paint** and **Erase** on static scene surfaces. A stroke is
one undo step. Select a placement in the group to adjust its transform. The
copies share the source geometry and materials, and group placements have no
colliders.

For an individual model, select it and set **Static Collision** in the
Inspector. Choose **Box** and adjust its dimensions for a simple crate, or
choose **Mesh triangles** for a static floor, ramp, or opening. Use **Show
Colliders** in the viewport to check the shape. Choose **None** to clear it.
Skinned and animated models remain available through **Model 3D**. Mesh
triangle generation and the instance group tools require static geometry.

Try this in `Warehouse.ascn`. Place a crate on the grid, then place a GLB floor
with a ramp and an opening. Set the crate's collision to **Box** and the floor's
to **Mesh triangles**. Paint a decorative group on the floor, then save and
reopen the scene. The GLB files supply geometry and materials, while the `.ascn`
stores placements and collision settings. In **Play**, a dynamic test object
should rest on the ramp and fall through the opening. Repeat the check in a
native export. Use **Scene Instance** to reuse the saved warehouse in another
level.

For decoration attached to a terrain asset, see [mesh instancing](doc:StudioTerrain#Mesh-instancing-and-solids).

## Place a 3D decal

Use **Decals** in the 3D viewport toolbar to put a project image on a wall or
an imported model. The Inspector holds the saved decals for each object.
See [3D Decals](doc:Decals)
for placement, editing and supported surfaces.

## Edit bone animation

On Windows and Linux, see [Generate animation with a signed extension](doc:StudioAnimationAuthoring#Generate-animation-with-a-signed-extension)
to enable an extension in Studio Tools, open its panel and save generated motion as
an editable clip. Tool authors can [choose a launcher location](doc:StudioTools#Choose-a-tool-launcher).

Select a Model 3D entity and open **Animator → Bone Keyframes**. Extract an editable
copy of an imported clip or create a clip from the rig's rest pose. Select bones,
tracks and timeline keys to edit translation, rotation, scale or morph weights.
Preview the model, use Undo/Redo, then explicitly **Save** the `.animlib` resource.
Autosave and tab switches retain animation drafts without writing them.
**Save and Bind** attaches a saved compatible library through the scene's own history;
the Skeletal Graph can then select its qualified clips. See
[Editing bone animation](doc:StudioAnimationAuthoring) for key commands, conflict recovery
and the shared agent/Studio Tools API. The offline **Authoring skeletal animation**
guide also covers Swift library construction and runtime graph references.

## MagicaVoxel models

A `.vox` file is imported and placed like any other model: it opens in the 3D
preview, **Add to Scene…** creates a **Model 3D** entity, and the model appears in
the scene viewport and in Play. A voxel file is self-contained, so import simply
copies it (repeated imports get a new name instead of overwriting).

The scene is imported as an entity hierarchy that keeps the MagicaVoxel node names
and transforms, so parts such as an arm can be picked and animated separately.
Keyframed transforms and models with several frames animate; the preview header
shows the frame count and rate, and Play/Pause controls the voxel timeline.
**Play animation** on the Model 3D component decides whether it starts playing.
MagicaVoxel is right-handed with Z up and the engine is left-handed with Y up,
so the import swaps those axes; a model keeps the look of MagicaVoxel's front view.

The Model 3D inspector has three voxel settings that apply to `.vox` sources only
and stay at their defaults for other formats:

- **Voxel size** (default 0.1) is the edge length of one voxel in world units.
- **Merge static voxels** merges parts without animation into one mesh. This lowers
  the draw count and removes hidden faces between parts, but merged parts can no
  longer be picked separately.
- **Voxel animation fps** (default 30) is the playback rate of MagicaVoxel frames.

Voxel materials are not imported yet: colors come from the palette and the model
uses one diffuse material. The model tools of the AI agent work with glTF only.

## Shape terrain

Open a scene and choose **Terrain** in the viewport toolbar. In the dock, choose
**Mesh Terrain** to join a static model to the ground or **Heightfield** to sculpt
height samples with Raise, Lower, Smooth or Flatten. Inspect the triangles with
the 3D viewport's **Wireframe** mode. See the [Terrain guide](doc:StudioTerrain) for a
worked join, heightfield tools, saved versions, and collision.

## Build levels with CSG

Use the [CSG level building guide](doc:StudioCSG) to create editable walls, floors and
openings in a 3D scene.

## Build and run

Choose **Build > Build Project** to build the project. Use **Play** in the
toolbar to run the selected target. The separate **Scene Play** command tests
the open scene inside Studio where available. **Build > Stop** stops the
current operation. Build Output and Problems show progress and diagnostics.

In desktop Studio, drag across a line in **Problems** or **Build Output** and
press **Ctrl+C** on Windows or Linux, or **Command+C** on macOS, to copy the
highlighted text. Use the copy button on the right to copy every line in the
current panel, including lines outside the visible area.

Use **Run Destination** beside **Play** to choose where the current build runs.
On a phone or tablet, open an AdaScript sample, choose **This device**, and tap
**Play** to open its local preview. In Studio Web, select **This browser** and
choose **Run**. For connected devices, simulators, and setup instructions, see
[Build & Export](doc:StudioBuildExport).

## Settings

Open **Settings** for editor preferences and **Project > Project Settings** for project configuration. Project Dependencies and Swift Package Tasks are available in the Project menu.

In standalone desktop Studio, open **Settings > General > Ada Studio CLI** to
set the executable path and check its version. See [Ada Studio CLI](doc:StudioCLI)
to install the command or use an existing copy.

## Read documentation offline

Choose **Help > AdaEngine Documentation** or use the **Documentation** button. These guides ship with the editor and are available without a network connection or an engine checkout. Search matches article titles and contents. Use the article list, section links, and Back and Forward buttons to navigate. Code examples and complete articles can be copied.

The offline library contains hand-written engine and AdaScript guides. Generated API reference pages and external websites are not included. External links are marked as requiring internet.

## Start scripting

Read [Getting started with AdaScript](https://docs.adaengine.org/adascripting/gettingstartedwithadascript/), then [AdaScript language](https://docs.adaengine.org/adascripting/adascriptlanguage/) and [AdaScript ECS](https://docs.adaengine.org/adascripting/adascriptecs/).


## Interactive agent forms

On macOS, ACP agents can stream native AdaUI forms and previews directly into
Agent Chat using the advertised A2UI catalog. Ask for an NPC configuration form,
edit the controls, and submit after the agent's turn finishes. The current values
return to the same conversation, and the agent can generate an editable preview.
**Open in UI Designer** creates a new `.ui` asset under `Assets/UI/AgentPreviews`;
refine it through the normal designer, undo/redo, and save workflow. Local form
edits persist with the chat. Invalid updates retain the last working form and
show an interface error; interrupted forms remain disabled until refreshed.
The separate iPhone chat path is not connected to these cards yet.
