# Standalone Steamworks 1.0 implementation plan

## Technical Context

Native Extensions remain the Ada Windows x64 game-only host. Give the manifest optional bounded integer settings and local dependency metadata. Store portable values with the existing extension selection and store sources as local preferences. Resolve pins when staging a session or export. Use an opt-in v2 entry point with a size-versioned context. The v1 table and entry point remain supported.

## Constitution Check

Keep the generic feature and user article in Ada. Put all Steam-specific source, metadata, fixtures, and user materials in AdaEngine/Steamworks. Retire preview-only engine code and tests because the preview has no users.

## Ownership and validation

- Extend Native Extensions manifest, settings, approval, launch snapshot, Windows loader and export.
- Describe the public settings, dependency and initialization contract in the native extension ADR and author guide. Update the DocC article and offline catalog. Publish the runnable achievement example in Steamworks.
- Cover the same host contract with a generic v2 fixture and the external Steam fixture. Keep v1 fixture coverage and run the Windows editor and rendered setup checks when available.
- Open or update the draft PRs separately. A verified Steam test app remains a release dependency.
