# Marketplace integration in Ada Studio

## User outcome

Windows and macOS Studio users can browse the live Ada Asset Store from an editor tab with
the same interactive grid and details pattern as External Asset Library. A project can
also import assets the user obtained through Fab or Unity. Ada AI can search for available
assets and explain their source and license through read-only tools.

The existing [External Asset Library design](external-asset-library.md) governs the saved
Fab and Unity library. The [plugin AI design](studio-plugin-ai-capabilities.md) governs
project access, schema validation, and entity references.

## Ada Asset Store

Open the Store from **Project → Ada Asset Store** in a project window on Windows or
macOS. The command creates or selects a single tab in the main editor group. The
tab starts closed when a project opens. It stays available with its browse state
as users switch to other workbench content. The tab close button and the standard
close-tab command for the focused Store return users to the group's selected
document. Closing an inactive Store tab preserves the current document and focus.
See the approved [Store tab specification](../../specs/003-asset-store-menu/spec.md).

Use the existing Studio controls, theme, and
English and Russian localization. Keep search, category, and sort visible above the
responsive cover grid. In wide layouts, the selected asset opens alongside the grid. In
narrow layouts, details replace the grid and Back returns focus to the selected card.
The details show the full title, author, cover, available gallery images, category, license,
and download action. Provide loading, retry, empty, and missing-cover states.
The [visual proposal](assets/studio-marketplace-integration.png) uses covers from
Quaternius and Kay Lousberg as credited by the [Ada Asset Store](https://store.adaengine.org).

Use the existing public Store backend for catalog, metadata, media, and ZIP downloads.
Page results and cancel stale queries. Resolve cover IDs against the Store origin and
cache images within byte and pixel limits. An item preview starts with its published images.
An eligible GLB can use the existing interactive viewport after the user obtains its package
and selects a model. Browse and search do not fetch archives.

Download a ZIP to a user-chosen destination with progress, cancellation, and an error state.
Studio installs a supported plugin only when the user chooses to install a validated package
and reviews the existing project permissions. Normal Store archives use the existing import
workflow. A user-selected destination remains managed by the user.

## Fab and Unity

Fab stays the source of acquisition and entitlements. The existing disk export and local-file
picker remain available. Add a Studio action to receive an export for the selected Fab listing
using the launcher's documented Custom Socket Export. Confirm the protocol and capture a
representative fixture from a real launcher before implementation. Studio owns a temporary
loopback listener, validates the bounded message, and lists supported models for the user to
select. It attaches the selected self-contained GLB only after the user confirms the listing
and file. A project switch, timeout, or plugin disable ends the receive session.
[Fab Custom Socket Export](https://dev.epicgames.com/documentation/fab/exporting-assets-from-fab-in-launcher#custom-socket-export)

Keep Unity acquisition in the signed-in editor through Package Manager. Provide links from the
saved listing and guide the user through exporting eligible content to GLB and attaching it
to the existing library. Verify compatible files with an actual allowed export. A live Unity
or Fab catalog adapter needs access documented or granted for catalog lookup, media, entitled
downloads, and agentic use as applicable. The initial handoff works without provider credentials
in Studio. [Unity package downloads](https://docs.unity.com/en-us/asset-store/downloads/purchase-asset-packages),
[Unity glTFast editor export](https://docs.unity3d.com/Packages/com.unity.cloud.gltfast@6.14/manual/ExportEditor.html),
[Unity Asset Store terms](https://unity.com/legal/as-terms)

## Ada AI and service ownership

- AdaEngine supplies typed Store search and details for the native gallery and Ada AI. Share
  the same HTTP client and sanitized metadata. The hosted Store tool surface can return titles,
  licenses, author, category, and public listing links. Search does not download, install, or
  delete an asset. Use a separate versioned Store addition so existing clients continue to work.
- AdaEngine continues to own project-local plugin grants and entity references. Complete the
  already approved existing plugin contract, including description metadata. Fab and Unity
  searches describe saved project listings until an authorized live provider is available.
- In ada_cloud, negotiate the versioned catalog, enforce mode policy server-side, and construct
  provider tool definitions from the canonical schema. The provider receives only the tool
  families that supported clients offer. Keep legacy clients on the present compatibility path.
  Verify with a hosted test deployment before enabling the new capabilities in production.

### Role search and compatibility evidence

The [Ada AI hybrid search specification](../../specs/031-store-hybrid-search/spec.md)
extends the public Store and hosted tool contracts. AssetStore owns ranking, scoped
compatibility evidence and transactional public visibility. The hosted and MCP
tools share role search with an explicit text fallback. The marketplace browse
path retains its own sort and pagination contract.

## Acceptance and documentation

Exercise the live Store in Studio on Windows and macOS, at normal and narrow widths, in
English and Russian. Verify search, category, sorting, pagination, selection, keyboard focus,
fallback artwork, and cancellation. Save a real Store ZIP, inspect an eligible GLB, and install
a fixture plugin through the normal consent flow. Verify the Fab launcher handoff and its
manual fallback. Verify the Unity editor export workflow. Test cancellation and malformed
packages and messages through production entry points.

In the test Cloud deployment, ask Ada AI to find an Ada Store asset and read its license,
then query a saved external listing with plugin access enabled. Repeat with access revoked
and with a legacy Cloud version. Validate that mutating actions cannot run through either
read-only tool surface.

Update [Editor Guide](../../Editor/Documentation/EditorGuide.md), [Studio Tools](../../Editor/Documentation/StudioTools.md),
and [Cloud AI](../../Editor/Documentation/CloudAI.md). Verify the walkthroughs, bilingual labels,
offline guide generation, and plugin ZIP packaging before review.
