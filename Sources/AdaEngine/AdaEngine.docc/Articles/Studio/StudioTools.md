# Studio tools with .ui panels

Install or create a project plugin with an interactive panel and commands for Ada AI.

For a local model client, files and folders, program execution, sockets or a
signed C++ library, start with [Desktop system plugins](doc:StudioSystemPlugins).
A source package uses manifest version 3 and Studio API 5. A signed package with
bundled executables or libraries uses extension protocol 5.

## Install a packaged plugin

In the **Ada Asset Store** tab, browse the **Tools** category and save the tool's
ZIP with **Download ZIP**. Select that archive with **Install local plugin ZIP**
to add the package to the open project.

Open **Project Settings → Studio Tools → Install Plugin ZIP**, select the downloaded ZIP,
and review access before enabling the plugin. On iPad, the button opens the system Files
picker. A package contains a root `plugin.json` manifest and an AdaScript `@tool` declaration
for the same ID. Put the package's `.ada` and `.ui` files in `Sources/` and use that prefix
for its workbench file in the manifest. Studio also accepts legacy flat ZIPs on the desktop
platforms they declare.
See the [External Asset Library walkthrough](doc:StudioGuide#Asset-Store).

## Support more than one Studio release

Call this helper from a tool action to choose a label for its current host.

```ada
@available(AdaStudio, 2.1, *)
func selectionLabel() { return "selection"; }

func panelLabel() {
    if #available(AdaStudio, 2.1, *) {
        return selectionLabel();
    }
    return "legacy";
}
```

Studio 2.1 and later return `selection`. An older or unversioned build returns
`legacy`. If only the newer Studio understands an import, enclose the import
and its uses in `#if available(AdaStudio, 2.1, *)` through `#endif`.

Tools and their helpers use the platform and release of the Studio running
them. The same applies to Studio project commands and asset generators.
These checks preserve the tool API level, manifest requirements and access
grants. A game system running in Play takes the fallback. Check `AdaEngine`
separately for an engine API.

## Choose a tool launcher

On Windows, Linux, and macOS, declare a primary `placement` in the AdaScript `@tool`
annotation. Enable the tool for the current project in Studio Tools.

| Placement | Where to open the tool |
| --- | --- |
| `panel.left` | Icon on the left tool strip. Click again to collapse the pane. |
| `panel.right` | Icon on the right tool strip. Click again to collapse the pane. |
| `workspace` | Icon beside the editor tabs. Studio opens one reusable, closable tab for the tool. |
| `menuBar` | Command under **Plugins** in the top menu bar. |

The optional `icon` accepts the Material Symbol names `animation`, `build`,
`search`, `settings`, or `view_in_ar`. You can also use the code point of a
bundled Studio symbol in `U+E71C` form. Studio uses its extension icon if the
name is missing or unavailable. Use `context: "asset.model3D"` to require an
active 3D model tab. Studio keeps the command visible and disables it in other
contexts. For multiple registered panels, use `panelID` to choose which opens.
Without that field, Studio uses the first registered panel.

```ada
@tool(id: "example.model-inspector", name: "Model Inspector", platforms: ["macos", "windows"],
      placement: "menuBar", icon: "search", context: "asset.model3D", panelID: "details")
class ModelInspector {
    func activate(editor) {
        editor.addPanel(id: "details", title: "Model Inspector", location: "right", ui: "Panel.ui");
    }
}
```

Save this source and a `Panel.ui` resource in the same project tool directory
under `Tools/`. See the panel example below for the resource format. After granting
access and opening a 3D model, choose **Plugins → Model Inspector**.

Signed desktop extensions declare `placement`, `icon` and `context` in the
signed manifest. Older tools and packages without placement metadata use their
existing Studio Tools route. The launcher uses the current project's grants.

### Register an asset gallery

Studio Tools API 3 lets a version 2 plugin manifest register a `workbench`
document under `Sources/`. The document declares its collection metadata and
a `scene` in the AdaUI format. Set the workbench document's `version` to `2`.
Compose the screen with standard stacks, conditional views and grids and the
Studio controls for buttons, inputs, thumbnails, and model previews. The package
provides its own labels and responsive layout, including its compact and wide
branches. Studio renders the document using the editor theme and platform input.

The document declares its sources and script callbacks for identifying a listing,
filtering records, and deciding actions on attachments. The filter receives
`rows`, `query` and `store` and returns IDs from those rows. Scene actions invoke
scoped collection operations such as `search`, `addRecord`, `chooseModel` and
`importModel`. Studio validates IDs and callback results, handles the file
picker and GLB importer, and stores data under `.ada-plugin-data/<plugin-id>/`
in the current project. File paths stay in Studio.

Ada AI handlers receive detached row data and validated arguments. The connected
provider must support Studio plugin tools and the project must grant AI access.
Each source value in the search schema comes from the installed workbench.

Install a newer ZIP through **Install Plugin ZIP** and review its access. External
Asset Library 3.0 supplies the complete gallery document. Updating from older
packages preserves current project data. When replacing a managed native-view
package, Studio can adopt its previous collection directory if the replacement
declares that directory and its contents match the collection format.

Browse the [External Asset Library example](https://github.com/AdaEngine/ExternalAssetsPlugin)
for a complete layout, script, and package builder.

### Request approved URLs

Studio Tools API 4 adds the `network` permission to a version 2 gallery plugin.
Declare the permitted destinations in `plugin.json`. Each rule combines an HTTPS
URL pattern, the allowed methods, and the operation: `json` for metadata requests
or `download` for files and thumbnails.

```json
"network": {
  "rules": [
    {"url": "https://catalog.example.com/v1/**", "methods": ["GET"], "operations": ["json"]},
    {"url": "https://*.cdn.example.com/assets/**", "methods": ["GET"], "operations": ["download"]}
  ]
}
```

A leading `*.` matches exactly one DNS label, so `*.cdn.example.com` matches
`eu.cdn.example.com` but not `cdn.example.com`. A trailing `/**` matches the path
and its descendants at a segment boundary. Patterns cannot contain queries, user
information, or wildcards on public suffixes such as `*.com`. Requests can carry
queries. Studio checks every request and every redirect before sending it. The
consent dialog lists the rules, and a new or wider rule requires renewed consent.

Callbacks return operations; they never wait for the network. Add the callback
names your scene actions use to `actions.commands` in the workbench document, and
name a `networkResult` callback. With API 4, workbench callbacks receive
`(editor, request)`. A callback returns an object with `state`, `operations`, and
an optional `status` line. Studio merges `state` into the `plugin` binding that
the `.ui` document reads, then runs each operation after the callback returns:

```ada
func fetch(editor, request) {
    var list = editor.network.getJSON("https://catalog.example.com/v1/models", ["q": request["state"]["query"]], null);
    list["context"] = ["step": "list"];
    return ["state": ["loading": true], "operations": [list]];
}

func networkResult(editor, request) {
    var event = request["event"];
    if (event["kind"] == "json" && event["status"] == "completed") {
        var file = editor.network.download(event["response"]["body"]["url"], "model-1", ["maximumBytes": 33554432], null);
        return ["state": ["loading": false], "operations": [file]];
    }
    if (event["kind"] == "download" && event["status"] == "completed") {
        return ["state": [:], "operations": [editor.network.attach(event["file"], "Model", "https://catalog.example.com/models/1", null, null)]];
    }
    return ["state": ["progress": event["fraction"]]];
}
```

`networkResult` receives each event with its `kind`, `status` (`running`,
`paused`, `completed`, `failed`, or `cancelled`), the operation's `context`, and
the bounded result. A JSON result has `response.status` and the decoded
`response.body`. A download reports `bytes`, `total`, `fraction`, and formatted
sizes, and completes with an opaque `file` reference. `pause` keeps the partial
file; downloading the same logical ID again resumes it with an HTTP range request
when the server's validator still matches. `cancel` discards the partial file.
`attach` validates a GLB, or a ZIP containing GLB files or a glTF model whose
buffers and PNG or JPEG textures are inside the same archive. Studio packs such a
glTF model into one GLB. The result is saved to a library listing that keeps the
existing preview and **Import into project** actions. When a ZIP holds several
models, the `attach` event lists them in `models`; call `attach` again with the
chosen name.

`editor.network` builds these operations:

| Builder | Operation |
| --- | --- |
| `getJSON(url, query, credential)`, `requestJSON(url, body, credential)` | JSON request; add `capture` (field names) to the returned map to replace signed URLs with references |
| `download(url, id, options, credential)`, `downloadReference(reference, id, options, credential)` | Resumable file download; `options` may set `maximumBytes`, `length` and `sha256` |
| `image(url, key)` | Thumbnail; a `StudioThumbnail` whose `reference` is `key` shows it |
| `pause(id)`, `cancel(id)` | Pause keeps the partial file; download the same `id` again to resume |
| `signIn()`, `submitCode(code)`, `session()`, `signOut()` | Provider sign-in and the current credential reference |
| `attach(reference, title, link, model, cover)`, `openURL(url)` | Save a download to the library; open a store page |

Add a `context` value to any operation to receive it back in the event. Studio
runs at most four downloads and 48 operations at once per gallery. JSON responses
are limited to 2 MiB, request bodies to 64 KiB, and downloads to 128 MiB. When the
gallery reopens, the `open` event lists paused downloads in `transfers`.

A plugin can declare `authentication` for a provider sign-in. Studio opens the
sign-in page in the system browser, exchanges the pasted authorization code at
the declared token URL, and stores the session in Keychain or Windows Credential
Manager. Scripts receive only a credential reference. Studio attaches the token to
requests for the declared `origins` only and removes it on cross-origin redirects.
`capture` replaces signed URLs in a JSON result with opaque references, which a
later `downloadReference` call can use. Ada AI actions cannot run network
operations. Closing the gallery or revoking access stops active transfers.

### Offer read-only actions to Ada AI

A version 1 manifest can declare `actions`. Each action has a unique ID, localized title,
`read` effect and implementation binding. A localized `description` tells Ada AI when
to use the action. Provide English and Russian text of up to 480 UTF-8 bytes each.
Studio continues to load version 1 manifests that omit the description. The studio-defined
`assetSearch` intent has a fixed schema. A custom `tool` action declares its input and output JSON object schemas
with `additionalProperties` set to `false`. Studio validates both the request and the result.
Tools that accept an asset reference declare its input field with `assetReferenceInput`.
Studio resolves only references issued to that plugin during the current Ada AI turn.

Copy the [AI Example](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/AIExample) folder into the project's `Tools/`
directory, enable the plugin and turn on **Allow Ada AI to use this plugin**.
With a compatible Ada AI connection, ask it to run the example status tool. The tool
returns a structured object containing a `status` property with value `ready`.
The version 1 AdaScript binding is synchronous. It receives a validated JSON string and returns a JSON
object string. It runs in a fresh restricted runtime without the editor context.
See [Ada AI permissions](doc:StudioCloudAI#Studio-plugin-intents-and-tools).

Studio APIs 1 and 2 support project-local AdaScript tools with a `.ui` panel in the
native macOS, Windows, or Linux workspace's right sidebar. Declare the desired hosts in `platforms`.
API 2 adds [animation authoring jobs](doc:StudioAnimationAuthoring) through the shared
Animator/agent service. API 1 retains its existing document capabilities.
Copy the complete [Animation Helper](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/AnimationHelper) into
`Tools/AnimationHelper` to inspect/extract/edit/save a clip with the job API.
Open **Studio Tools** using the wrench icon,
review the access dialog and click **Allow and Enable** before the tool code or
its `.ui` is activated. The panel contains the tool interface plus reload/settings
icons. Enablement, versions and access management live in **Settings → Project →
Studio Tools**. **Revoke Access** immediately retires panels and pending actions.

Tools are disabled by default. Grants are stored locally per project. Changed
source location, API, platforms or permissions require consent again. Earlier
implicit Enable records require confirmation in this explicit consent flow.
**Not Now** leaves the tool inactive; opening the panel or reloading does not
repeat the prompt until access is reviewed explicitly in settings.

Each folder immediately under the project's `Tools/` directory is a tool module.
Its `.ada` sources and relative imports are compiled together. IDs must be unique
across the project. Symbolic-link modules/sources are skipped. The reserved
project-level `Tools/` directory is excluded from the AdaScript game source loader,
including when the project's source root is `.`.

```
Tools/LevelHelper/
    LevelHelper.ada
    LevelHelper.ui
```

Copy [the complete Level Helper example](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/LevelHelper) into
this location in an existing project, open a scene, approve the tool access, choose the
count and click **Generate**. Undo reverses the entire batch; ordinary Save
persists it. The example creates empty entities with Transform components.

## Lifecycle and UI contract

On Windows x64 and Linux x64, an animation extension can ship the Studio tool and native worker in a
signed archive. **File → Install Extension from File…** verifies the signature
and file digests. Check the publisher fingerprint and enable the installed
release in the current project's Studio Tools. See [the animation workflow](doc:StudioAnimationAuthoring#Generate-animation-with-a-signed-extension).

The protocol 4 archive manifest identifies the signed `.ada` source with `entryPoint`,
the native executable with `worker`, and the target with `platform` (`windows-x64`
or `linux-x64`). Set `transport` to `native`. Studio starts the verified executable
with one absolute path to the protocol 3 job request. The `@tool` ID matches
`extensionID`. The tool declares placement and registers the package's signed
`.ui` with `editor.addPanel`. API 2 tools can request the `editor.animations.read`,
`editor.animations.preview` and `editor.animations.write` permissions their panel uses.

Windows workers use an `.exe` entry point. Studio gives the declared Linux worker
permission to execute when staging the package. The extension owns any language
runtime, dependencies, and setup messages. Install a matching native archive to
upgrade an earlier package. Existing `.animlib` files remain portable.

From a panel action or a `result` notification, a verified and enabled package
can submit a map with `editor.requestExtension`. Other notifications update
tool fields. To start work, pass `action: "run"` and the package's
`parameters` map. Studio provides the authorized rig binding to that package's
worker. The `onExtensionEvent(editor, notification)` callback receives `context` with
`model` and `language`, `progress` with `code`, and `result` with a session-scoped
`result` handle. Use the handle with `preview`, `discard` or `save`. Supply `name`
when saving. An action can submit `cancel` to stop the active job. Studio reports
`previewed`, `discarded`, `saved`, `cancelled` and `failed` events to the tool.
Handles expire when the panel closes, consent changes or the originating target
becomes stale. This interface is limited to the owning signed package. Project
tools use `editor.animations.submit` and `editor.animations.poll` for their jobs.

`@tool` supplies metadata. `activate(editor)` registers panels with:

```adascript
editor.addPanel(id: "helper", title: "Helper", location: "right", ui: "Panel.ui");
```

`ui` is relative to the declaring `.ada` source and must resolve inside its tool
module. API 1 supports up to eight uniquely named right-sidebar panels per tool.
`deactivate()` is optional; registrations are always removed by the host when the
tool is disabled or its project closes.

The `.ui` file uses the existing Designer, typed inputs, bindings and named
actions. Each declared input must have an `@export` scalar field of the same name
and compatible type in the tool class. Booleans, strings, integers and floating
point fields are supported. Numeric UI values written to integer fields must be
exact integers. UI defaults are for Designer preview; the running tool's exported
values initialize the actual panel.

An action named `generate` invokes `func generate(editor)`. Callbacks must be
synchronous. The first parameter named `editor` receives typed language tooling.
Input edits remain in the panel's data context and are copied to exported fields
before an action; exported values are copied back after it. AdaUI construction
never calls the script VM. Actions are queued in order after the UI callback,
with a detached snapshot of inputs and the originating scene. Disabled or replaced
panels discard pending actions.

## Scene capabilities

`editor.scenePath`, `editor.sceneRevision` and `editor.entityCount` read the
originating scene snapshot and require `editor.documents.read`.
`editor.createEntity(name, x, y)` stages a root-level entity with a Transform and
requires `editor.documents.write`. An action may stage up to 256 entities.

The host applies the complete batch to the open document only after a successful
callback. A changed active document, stale revision, read-only scene or invalid
operation rejects the batch. Changes use the production scene model, dirty state
and document Undo/Redo history, preserving the user's selection and tool panel.
A failed script does not commit queued edits.
Script field changes themselves are not scene undo steps.

## Reload and execution boundaries

**Reload**, saved filesystem changes and dirty open tool documents reload the
module/panels. Valid `.ui` reloads retain input values. Successful script reloads
replace the instance and registrations; invalid source/UI leaves the previous
working version active and reports the error. Permission metadata changes retire
the old version until it is enabled again. Invalid discovery retains the existing
working set and reports its diagnostic.

The tool runtime uses the restricted AdaScript profile and bounds loops/functions,
callback time, VM allocation blocks, stack and recursion. API 1 panels use document read and write permissions. They have no direct
access to editor models, native handles, processes, network or workspace files.
In [API 5](doc:StudioSystemPlugins), a changed package suspends access and
retires its jobs until reviewed. A scoped file operation has no scene Undo.
Only the supervised executables and native adapters run in separate processes.

The static language catalog includes planned command/menu/formatter/settings/event
APIs. Those registrations are not implemented by this panel host. The original iPadOS sidebar tools,
AdaScript `@view` panels, async tool callbacks and distribution/marketplace support
are not part of API 1's current macOS implementation.

## Studio Tools in the editor

![Studio Tools in the native macOS workspace](StudioTools.png)
