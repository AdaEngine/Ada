# Steamworks native extension tasks

- [x] T001 Record the 1.0.0 decision and scope. Verify StoreRelease.version in [data model](data-model.md).
- [x] T002 Record Red for the native package/adapter and implement SteamSession.request in [data model](data-model.md). Exercise the real ABI and the fixture Steam callbacks.
- [x] T003 Resolve NativePackage.SDK dependency, LocalApproval.fingerprint and GamePayload.files in [data model](data-model.md). Exercise disabled, updated and changed SDK cases.
- [x] T004 Route Store and settings ZIP installs, surface SDK configuration and consent, prevent legacy/native double activation, and stage the same payload for Window Play and export.
- [x] T005 Update the Steamworks and native extension guides, public ZIP instructions and localizations. Run documentation and Windows suites.
- [ ] T006 Run real Windows Play and relocated export. Confirm a fresh achievement through a Steam test depot, run independent contribution review and complete release verification.
- [ ] T007 Publish the verified native-v1.0.0 source and ZIP and the Ada Asset Store Tools listing. Verify anonymous download integrity.
