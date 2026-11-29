# Network access for Studio plugins and live Fab imports

Status — Proposed for approval

## Outcome

A user can install one ExternalAssetsPlugin ZIP in Studio on Windows, macOS, or
iPadOS, search the Fab catalog, inspect result thumbnails, sign in to Epic, and
download an available GLB. An interrupted download can resume. The downloaded
model opens in the existing interactive preview and can be imported into the
project. The same plugin retains its saved Fab and Unity listings, local Files
import, and Ada AI search of the saved library.

This extends the [standalone plugin runtime](external-asset-library-plugin-runtime.md)
and the [iPad workflow](external-asset-library-ipad.md). It replaces the browser-only
Fab workflow where the provider supports the live operations. Provider-specific
requests, response models, and import decisions belong to ExternalAssetsPlugin.
Studio owns the reusable network, browser, storage, and GLB operations.

## Studio Tools API

Extend the existing Studio Tools capability and project-consent system. A plugin
declares its HTTPS destinations and network operations. A new or expanded grant
is reviewed in Studio Tools. Keep the contract versioned so older tools and installed
libraries continue to load.

| Capability | Script input | Result |
| --- | --- | --- |
| `editor.network.getJSON` | HTTPS URL, optional credential reference | HTTP status and bounded, decoded JSON |
| `editor.network.requestJSON` | Declared GET or POST request, typed body, optional credential reference | The same result shape for authenticated metadata and manifest requests |
| `editor.network.download` | HTTPS URL, logical transfer ID, optional credential reference, expected length and digest when provided | Progress and an opaque project-scoped file reference |
| `editor.network.pause`, `cancel` | Transfer ID | Current transfer state; downloading the same ID again resumes it |
| Browser sign-in and credential binding | Declared provider configuration | Sign-in state and an origin-scoped credential reference |

Use the existing pattern for host jobs. An AdaScript callback enqueues an operation
and returns a job reference. Studio performs I/O after the callback succeeds and
delivers typed completion or progress to the originating plugin. Workbench and
collection callbacks can drive the same API without holding the AdaScript VM across
I/O. Project changes, disablement, and revocation cancel active work and invalidate
old callbacks. Explicit cancellation discards uncommitted data. Pausing preserves
the resumable state.

Reuse Studio's URLSession transport and secure platform storage. Authorize each
destination and redirect, bind credentials only to their declared origins, and limit
the time, response size, concurrent requests, and on-disk transfer size. Keep tokens,
signed query strings, and filesystem paths out of plugin results, logs, project files,
and Ada AI. Keep completed files and paused partials project-scoped. Convert a
download into a library attachment only after the host validates it.

## Allowed network URLs

Declare network rules in `plugin.json`. Each rule combines a URL pattern, the
allowed HTTP methods, and the permitted operation. Studio Tools displays these
rules during project consent. The following domains illustrate the manifest
shape. The plugin supplies the actual provider and CDN domains.

```json
{
  "network": {
    "rules": [
      {
        "url": "https://catalog.example.com/v1/listings/**",
        "methods": ["GET"],
        "operations": ["json"]
      },
      {
        "url": "https://auth.example.com/oauth/token",
        "methods": ["POST"],
        "operations": ["json"]
      },
      {
        "url": "https://*.cdn.example.com/assets/**",
        "methods": ["GET"],
        "operations": ["download"]
      }
    ]
  }
}
```

- Match the HTTPS scheme and effective port exactly. Use 443 when the pattern
  omits the port. Reject user information, fragments, and queries in manifest
  patterns. Request queries are allowed for filters, pagination, and signed
  downloads. They do not participate in matching or appear in consent and logs.
- Match canonical DNS labels. A leading `*.` matches exactly one nonempty label
  and can appear only once. For example, `*.cdn.example.com` matches
  `eu.cdn.example.com`. The base domain, deeper names, and domains with added
  suffixes require their own rules. Reject wildcards on public or shared suffixes
  such as `*.com` and `*.github.io`.
- Match a literal path exactly. A terminal `/**` covers descendants at a path
  segment boundary. For example, `/assets/**` matches `/assets/model.glb` and
  `/assets/2026/model.glb`. Reject invalid encodings, dot segments, and encoded
  path separators before authorization. Compare a normalized path and preserve
  the original request encoding for valid signed URLs.
- Enforce the policy before sending the initial request and before following each
  redirect. Recheck the destination, effective HTTP method, and operation for
  every hop, including redirects received during resume. A CDN URL returned by
  the provider needs a matching rule in the existing grant. Only explicit
  origin bindings can attach a credential reference to a request. On a
  cross-origin redirect, drop authentication headers and cookies.
- Record consent against the effective set of rules. Adding a rule, widening its
  URL pattern, or adding a method or operation requires renewed consent before
  the new access works. Reordering entries or removing access does not expand
  the grant. When access is removed, cancel affected transfers and revalidate
  any later resume against the current rules. An empty policy grants no network
  access. A denied destination fails before I/O with an error identifying the
  destination host and operation.

## Fab implementation

1. The catalog shows paged search results by name and compatible format, with a
   bounded thumbnail cache. A new query cancels stale work. The plugin translates
   provider errors and rate-limit responses into recoverable UI states.
2. The plugin initiates sign-in on user action, following the GodotFab flow.
   Studio opens the provider's sign-in page in the system browser. The user
   copies the authorization code the provider shows after sign-in and pastes it
   into the gallery. Studio exchanges the code at the token endpoint declared in
   the manifest, using the Epic Launcher client that GodotFab uses, then stores
   the session in Keychain or Windows Credential Manager. The plugin receives
   only an opaque credential reference, and Studio attaches the token only to
   the declared origins. Sign-out cancels authenticated transfers and clears the
   stored session. The consent dialog names the token endpoint, the client, and
   the receiving origins. A later release can replace pasting with a browser
   callback where the provider allows one.
3. The plugin resolves a listing's available GLB files and the user's entitlement,
   then requests the provider's authorized download information. Paid or
   unclaimed items retain **Open in Fab**. After the user acquires access in Fab,
   they can refresh and retry from the same detail view.
4. Persist verified transfer checkpoints. For a direct HTTP file, use the
   provider's range support and a stable validator or artifact identity. Validate
   `Content-Range` before appending and restart with a visible status if the file
   changed or the server cannot resume. For a provider manifest, the plugin owns
   manifest interpretation and selects the parts to fetch. Studio can provide
   bounded generic operations for staging, decompressing, verifying, and
   assembling byte ranges. Retry only missing or invalid parts. Resolve fresh
   authorized URLs if the original URLs expire.
5. Accept a self-contained GLB or a verified ZIP containing one or more valid
   GLBs or glTF models. Fab delivers its glTF format as a ZIP with a `.gltf`
   document, `.bin` buffers and PNG or JPEG textures. Studio packs such a model
   into one self-contained GLB in memory: it resolves only relative URIs inside
   the same archive, rejects traversal, absolute and remote references, embeds
   buffers and textures, and enforces the 32 MiB model limit before the normal
   GLB validation. Let the user choose when several models are available. The plugin calls
   the existing Studio attachment, 3D-preview, and import operations. A failed
   transfer or import preserves any previous model. Removing a download preserves
   the listing and any independently imported project asset.

GodotFab establishes the interaction and job model. Its adapter uses undocumented
Fab endpoints and a Launcher OAuth client. Epic's public account documentation
establishes an OAuth flow for registered applications. It does not establish that
the resulting tokens can access Fab entitlements or download endpoints. Verify
catalog, preview, and entitled GLB access with the chosen integration before
enabling live Fab in the distributed ZIP. If provider access is unavailable, the
general API and deterministic plugin fixtures still work, and the existing
browser and Files path remains available. Treat live Fab acceptance as blocked
until a real entitled download is verified.

[GodotFab flow](https://github.com/alextrevisan/GodotFab/blob/c20ecb460a8fc960319c0ca43eaa8878f5b8deaf/README.md#how-it-works)
 · [Epic account authentication](https://dev.epicgames.com/docs/web-api-ref/authentication)
 · [Fab purchase and download](https://dev.epicgames.com/documentation/fab/purchasing-and-downloading-assets-in-fab)

Unity keeps its existing storefront and local import workflow. The generic API
can serve a Unity adapter when verified catalog and download access is available.
FBX, Unreal conversions, and buy or claim automation are outside this GLB
workflow. Ada AI retains its separate read-only saved-library grant.

## Interaction and iPad

Use the [rendered proposal](assets/studio-plugin-network.png) for the additional
controls. The desktop view combines the existing grid and details panel. The
iPad narrow view uses the existing details navigation and 44-point action
targets. **Fab catalog** discovers online assets. **Saved** uses the existing
search and store filters. Model details show one applicable primary action
across sign-in, download, paused, and ready states. Keep input, selection, and
keyboard focus through sign-in, navigation, and async updates. On iPad, recover
paused or interrupted downloads after returning to the app or reopening the
project. Completion while the app is suspended is outside the initial contract.

## Verification and user documentation

- Exercise the general API with a second plugin and a deterministic HTTP test
  server. Cover exact and wildcard matching, suffix and path boundaries,
  encoded paths, method and operation restrictions, redirect denial before I/O,
  credential stripping between origins, and consent on broadened rules. Cover
  malformed JSON, bounded errors, project isolation, revoked access, byte-range
  resume, invalid ranges, expired URLs, changed artifacts, and duplicate jobs.
- Exercise a real Fab listing, real Epic sign-in, and an entitled GLB. Interrupt
  the first transfer, prove that completed bytes or chunks are reused, reopen
  the project, preview the file, and import the model. Check unowned items,
  loss of service, expired authentication, and local removal with a separate
  project copy present.
- Install the same ZIP on Windows, macOS, and iPad. On an iPad development build,
  exercise sign-in and return from the system browser, network interruption and
  resume, Files fallback, touch layout, orbit and zoom, and project import. Check
  English and Russian labels, narrow and wide layouts, and relevant default,
  focus, pressed, disabled, empty, and error states. Record simulator and device
  evidence separately.
- Update the **Asset Store** walkthrough in
  [Editor Guide](../../Editor/Documentation/EditorGuide.md) and add a minimal
  `getJSON` and `download` example with manifest URL patterns under
  [Studio Tools](../../Editor/Documentation/StudioTools.md). Link from the plugin
  README, exercise both walkthroughs from the packaged ZIP, and regenerate and
  verify the bundled guides with `Editor/scripts/update-offline-documentation.py`.
