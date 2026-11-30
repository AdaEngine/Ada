# Studio plugin networking implementation

## Scope and sequence

1. Add versioned destination rules to the plugin manifest, separate network
   consent, and test wildcard matching and redirect authorization.
2. Reuse bounded native HTTP streaming and project storage for asynchronous JSON
   and resumable downloads. Keep transport errors, checkpoints, and file references
   host-owned. Verify resume using an interruptible local fixture.
3. Extend workbench callbacks to return typed job requests and accept bounded
   completion state. Add browser authentication and credential binding through
   the existing platform authentication services. Keep Ada AI callbacks detached.
4. Connect Fab catalog search, thumbnails, sign-in, entitled downloads, and GLB
   attachment in the separate ExternalAssetsPlugin package. Use the existing
   preview and import path. Keep Unity and Files fallback reachable.
5. Exercise the packaged plugin in native Studio. Verify real provider access
   before claiming live Fab support. Record iPad simulator and device evidence
   separately. Update Studio Tools, the Editor Guide, and the plugin README.

## Evidence

The primary integration suites exercise production manifest decoding, permissions,
network dispatch and project storage with a deterministic transport. The
provider-level fixtures cover normalized search results, entitlement failure and
resumable GLB import. Windows and iPad UI verification use the same ZIP. Native
Epic sign-in and available GLB access require an authorized provider configuration.
Review the final code, package source and validation in a separate context.
