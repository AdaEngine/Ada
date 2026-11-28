# Studio tools with .ui panels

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
See the [External Asset Library walkthrough](EditorGuide.md#asset-store).

### Register an asset gallery

Studio Tools API 3 adds the `assetGallery` workbench template. A version 2 package
sets `workbench` to its `.ui` declaration, such as `Sources/AssetLibrary.ui`. The declaration chooses the template,
sets the localized tab title, lists store choices, and names callbacks in the AdaScript
tool. Studio mounts the responsive gallery and runs a callback with detached records
when the user searches, adds a listing, or requests a change to a local attachment.

For example, a filter callback receives `rows`, `query` and `store` and returns a list
of asset IDs from those rows. The script can update its search rules in a subsequent
ZIP. The host checks returned IDs, handles the file picker and GLB importer, and stores
each plugin's library under `.ada-plugin-data/<plugin-id>/` in the current project.
The script receives asset IDs and local availability flags. Studio keeps file paths
and preview rendering in the host.

Version 2 package AI handlers receive the same detached row data and the validated
tool arguments. Their callbacks return maps or lists through the restricted runtime.
Studio still requires project AI access and validates the returned data before the
model sees it. This also applies on iPad when the connected Ada AI provider supports
Studio plugin tools. Install a higher package version through **Install Plugin ZIP** and
review its access. Existing External Asset Library records are adopted on activation.

Browse the [External Asset Library example](https://github.com/AdaEngine/ExternalAssetsPlugin)
for a complete layout, script, and package builder.

### Offer read-only actions to Ada AI

A version 1 manifest can declare `actions`. Each action has a unique ID, localized title,
`read` effect and implementation binding. A localized `description` tells Ada AI when
to use the action. Provide English and Russian text of up to 480 UTF-8 bytes each.
Studio continues to load version 1 manifests that omit the description. The studio-defined
`assetSearch` intent has a fixed schema. A custom `tool` action declares its input and output JSON object schemas
with `additionalProperties` set to `false`. Studio validates both the request and the result.
Tools that accept an asset reference declare its input field with `assetReferenceInput`.
Studio resolves only references issued to that plugin during the current Ada AI turn.

Copy the [AI Example](Examples/StudioTools/AIExample) folder into the project's `Tools/`
directory, enable the plugin and turn on **Allow Ada AI to use this plugin**.
With a compatible Ada AI connection, ask it to run the example status tool. The tool
returns a structured object containing a `status` property with value `ready`.
The version 1 AdaScript binding is synchronous. It receives a validated JSON string and returns a JSON
object string. It runs in a fresh restricted runtime without the editor context.
See [Ada AI permissions](CloudAI.md#studio-plugin-intents-and-tools).

Studio APIs 1 and 2 support project-local AdaScript tools with a `.ui` panel in the
native macOS/Windows workspace's right sidebar. Declare the desired hosts in `platforms`.
API 2 adds [animation authoring jobs](AnimationAuthoring.md) through the shared
Animator/agent service. API 1 retains its existing document capabilities.
Copy the complete [Animation Helper](Examples/StudioTools/AnimationHelper) into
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

Copy [the complete Level Helper example](Examples/StudioTools/LevelHelper) into
this location in an existing project, open a scene, approve the tool access, choose the
count and click **Generate**. Undo reverses the entire batch; ordinary Save
persists it. The example creates empty entities with Transform components.

## Lifecycle and UI contract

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
callback time, VM allocation blocks, stack and recursion. It exposes no direct
editor models, native resource handles, process, network or workspace file APIs.
This is an in-process scripting profile, not OS process isolation. The supported
permissions in this first slice are document read/write; other requests fail.

The static language catalog includes planned command/menu/formatter/settings/event
APIs. Those registrations are not implemented by this panel host. The original iPadOS sidebar tools,
AdaScript `@view` panels, async tool callbacks and distribution/marketplace support
are not part of API 1's current macOS implementation.

## Verification

The initial macOS slice was checked on 2026-10-10 with 12 passing
`EditorStudioToolsTests` in the initial slice and clean SwiftLint for the new source/test files.
The native Studio window mounted the sample `.ui`, executed Generate to add three
entities, retained the selected entity and the tool panel, and removed the entire
batch through ordinary scene Undo. The tests also cover Redo and Save/reopen.

![Studio Tools in the native macOS workspace](Images/StudioTools.png)

Validation used an isolated SwiftPM scratch directory and a temporary VFS overlay
for unrelated existing compilation errors in `EditorAgentAssetTools.swift`,
`EditorProjectPublisher.swift` and `EditorPublicationTests.swift`; those sources
were not edited for this feature. A broader 33-test UI/LSP run reported four
issues in existing annotation/view diagnostics and Designer Inspector layout
expectations. This is focused tool-path evidence, not a passing full Editor suite.

The explicit consent/settings flow additionally passed 24 tool and settings-tree
tests on 2026-10-10, including cancellation, stale requests, legacy grants and
revocation through the full Project Settings page.
