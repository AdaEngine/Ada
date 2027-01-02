# Ada Mirror tasks

## Foundation

- [x] T001 Record focused Red for host status transitions in Editor/PlayerConnect/Tests and separate launcher metadata in Tools/Android/tests.
- [x] T002 [US1] Add portable sockets, lifecycle guards, pairing and recovery in Editor/PlayerConnect. Verify actual loopback and record Green and Refactor.

## User journeys

- [x] T003 [US1] Build the Android receiver via Editor/Package.swift and Editor/Platforms/Android. Wire lifecycle, discovery, private session validation and Android startup to the shared player. Verify production manifest, Java and both ABIs.
- [ ] T004 [US2] Implement approved AdaUI states, safe areas, accessible actions and language switching in Editor/Sources/AdaEditor/Player and localisation catalogs. Test presentation and failure handling.
- [ ] T005 [US3] Rename visible desktop and iOS labels, support direct pairing, maintain saved destinations and packaging compatibility. Test existing project packaging, channels and UI.
- [ ] T006 [US1] Verify real play, logs, input, redeploy, stop and recovery on emulator and phone, LAN and direct routes. Check Apple and Windows regression coverage, layout states, scaling and screenshots.

## Delivery

- [x] T007 Update PlayerPreview, Studio guides, navigation and offline snapshot. Verify the example, DocC, localisation and guide checks.
- [ ] T008 Run convergence, contributor validation, independent review, resolve findings and verify Done. Report missing platforms explicitly.
