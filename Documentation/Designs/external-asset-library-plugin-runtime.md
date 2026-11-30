# External Asset Library as an independently updatable plugin

Status — Proposed

## Outcome

The ExternalAssetsPlugin repository owns the source that drives the library. A user installs
the ZIP in a compatible desktop Ada Studio build and can update library behavior by installing
a new ZIP. The existing library appearance and workflow follow the
[approved gallery design](external-asset-library.md).

The original ZIP selected a native view and native AI actions. The current package
ships the workbench scene and its action callbacks. Studio supplies a catalog of reusable
AdaUI controls and a project-scoped collection interface. The same interface serves
Windows, macOS, and the full editor on iPad.

## Ownership

- The plugin owns its workbench contribution, listing records, Fab and Unity URL rules,
  title search, source filters, and the decisions behind attaching, importing, and removing a
  local model. Its source owns the read-only Ada AI search and detail handlers. Publish these
  scripts, their UI declarations, the manifest, and the package builder in ExternalAssetsPlugin.
- Studio owns the AdaUI controls, workbench and viewport, file pickers, model validation and
  rendering, archive installation, project permissions, and the lifecycle of running tools.
  Expose these as reusable capabilities for plugin code. Bind the approved gallery layout to
  plugin-provided state and actions through the Studio UI bridge.
- Use the official storefront links and local GLB workflow defined in the existing design.
  Direct catalog integration and account-entitled downloads remain governed by that design.

## Studio Tools interface

Use a versioned manifest and the existing restricted AdaScript runtime. Add workbench
registration, typed collection and selection bindings, and scoped project storage. A plugin
can open an HTTPS page, choose a model or cover, stage a checked copy, request a preview, and
import a model through host operations. Use opaque file references across the runtime boundary.
The host validates requests against the active plugin, project, and permission grant. Long
operations run in the host and deliver a result only while the originating tool is active.

Run the plugin's AI handlers with a read-only snapshot of its own listing data under the
existing AI grant and schema validation. Keep local paths and file contents in the host.
Continue resolving asset references within the current AI turn and plugin. Revoke workbench,
storage, and AI access when the plugin is disabled or the project closes.

An independently built Swift component could move the source into a different repository.
It would still need a Studio build to distribute changes. The scripted contract lets the
existing ZIP installer publish and update behavior.

## Compatibility and verification

Preserve the plugin ID and existing project libraries. Continue to load legacy scripted panels. Packages that selected the former native
gallery can be replaced by the new ZIP using the same plugin ID. On upgrade, migrate existing listing IDs and file references atomically and
keep the previous installation working if package validation or migration fails. A package
that requires the new interface reports incompatibility on older Studio builds.

On Windows and macOS, install a ZIP built from ExternalAssetsPlugin in a fixture project.
Exercise title search, store filters, previews, local import and removal, and Ada AI search
and details. Verify revocation, project isolation, update failure recovery, and migration of
an existing library. Install a second ZIP that changes search behavior and demonstrate that
the same Studio binary exhibits the new behavior. Check the approved gallery layout in its
wide and compact states on both platforms.

Update `Editor/Documentation/StudioTools.md` for plugin authors and link the workflow from
`Editor/Documentation/EditorGuide.md`. Walk through installing the release ZIP, inspecting
its source and capabilities, and updating it in a fixture project. Verify the example,
source links, and offline guide generation before independent review.
