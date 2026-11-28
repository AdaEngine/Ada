# External Asset Library for iPad

Status — Proposed

## Outcome

Use one External Asset Library ZIP on Windows, macOS, and iPadOS. On iPad, open a
project and choose **Project Settings → Studio Tools → Install Plugin ZIP**, then
select the archive in Files. After reviewing project access, open the library in the
workbench, attach a GLB from Files, inspect it in 3D, and import it into the project.
Ada AI can search saved listings and read their details after the project grants
the plugin AI access.

This design extends [the plugin runtime contract](external-asset-library-plugin-runtime.md)
and retains [the existing asset library workflow](external-asset-library.md). The
[rendered proposal](assets/ipad-external-asset-library.png) shows settings, the wide
workbench, and the compact detail flow using Studio's existing theme and preview assets.

## Installation and package layout

Use the shared Studio Tools installer and an iPad-only entry to the existing UIKit
document picker from the active project window. The Files picker supports on-device,
iCloud Drive, and other enabled document providers. Hold the selected file's access for
the bounded read, stage a project-owned copy as needed, and release access on completion
or cancellation. Project switches invalidate pending reads and UI results.

Publish one archive for all three platforms with this layout:

```text
ExternalAssetLibrary.zip
  plugin.json
  Sources/
    ExternalAssetLibrary.ada
    LibraryController.ada
    AssetLibrary.ui
```

Use the same layout for source control. Keep packaging and publishing files beside
`plugin.json` in the repository. The manifest points to `Sources/AssetLibrary.ui`, and
relative AdaScript imports resolve from the importing file's directory. Declare iPadOS
in the package alongside macOS and Windows. The installer validates the manifest's
workbench path against the detected package layout. Document the Studio build required
for the new layout. Existing Studio versions already reject paths below `Sources/`.

Continue loading installed plugins and ZIPs that use the old root-level layout on their
declared platforms. Validate the new `Sources/` paths before materializing any files.
Use the same validated relative paths for discovery, receipts, updates, and uninstall.
Reject mixed source layouts, path escapes, aliases, and mismatched workbench paths.
Keep the existing plugin ID, data, and rollback behavior when upgrading a managed package.

## iPad workspace and GLB

The full editor already runs on iPad. Enable its Studio Tools host and settings there
with an explicit device and platform capability check. Keep the phone workspace's
tool inventory and navigation intact. Reuse the AdaUI gallery, shared controls, and
Metal-backed model preview. The wide workbench shows the grid beside details. In
narrow windows the detail page replaces the grid and Back restores its selected card.

Reuse the gallery's project-local file handling. **Add GLB from Files** attaches a
self-contained `.glb` after validation. **Import into project** copies the managed
model into the project's asset root and refreshes the project file list. A cancelled
picker or invalid file keeps the current asset and preview intact. Imported assets and
the original Files document remain available after removing the library's local copy.

The viewport supports drag orbit and pinch zoom. Provide visible Zoom out, Reset view,
and Zoom in buttons with accessible labels. A touch outside the viewport scrolls the
detail page. Use 44-point or larger targets throughout settings and the gallery. Avoid
hover-only controls and keep the search field visible above the software keyboard.

## Ada AI

The iPad full-editor agent uses the shared workspace and grouped tool contract. Append
the existing plugin tools for the active and approved iPad gallery. Use the existing
plugin-capable contract when the provider advertises it. Keep external desktop MCP
tool registration out of the iPad path. Preserve workspace-generation checks and the
separate per-project AI grant. The model receives titles, stores, opaque per-turn asset
references, and local availability. Imports, deletion, and filesystem reads remain
user actions. A provider without matching contract support leaves gallery search usable.

## Verification and documentation

- Build one package, install it through Files on iPad and the existing picker on both
  desktop platforms. Verify old flat packages, upgrades, rollback, and malformed paths.
- Use the existing `AdaEditor-iPadOS` simulator scheme and the simulator launch procedure
  in `script/shader_graph_apple_validation.sh`. On an iPad simulator and physical iPad
  where available, exercise Files and iCloud Drive
  imports, cancellation, failed GLB validation, 3D gestures, native touch controls,
  import, and removal. Check wide and narrow Split View, software keyboard, VoiceOver,
  large text, and English and Russian labels. Record which devices and states were used.
- Test Ada AI search and details with the grant enabled and revoked, after a project
  switch, and with an older provider contract. Verify the iPhone tool inventory is unchanged.
- Update `Editor/Documentation/StudioTools.md` and its navigation in
  `Editor/Documentation/EditorGuide.md`. Keep the `ExternalAssetsPlugin` README and
  packaging instructions aligned with the new layout. Run offline guide generation and
  verify the documented installation and GLB walkthrough using the packaged ZIP.

Technical acceptance uses a runnable iPad development build. App Store distribution
of imported editor scripts is subject to Apple's review of the actual implementation
and distribution model. [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/#software-requirements)
