# Tasks

- [x] T001 Register exact files and add a real signed fixture ZIP from a separate publisher and provider ID. Reproduce package acceptance and record Red. [FR-001, FR-002, FR-005, SC-001]
- [x] T002 Implement and validate the neutral signed package verifier, installation and publisher/version binding. Test failed and tampered updates and uninstall. [FR-002, FR-005, SC-001, SC-003]
- [x] T003 Add the bounded generic clip worker job, cancellation and output validation. Integrate published preview/save through the existing animation workspace and exercise the real paths with a fixture worker. [FR-004, FR-005, SC-002, SC-003]
- [ ] T004 Mount the installed extension panel in Studio Tools with localized provider fields and job states. Wire explicit enablement, disable, uninstall and installer commands. Verify the default Studio UI and active panel layout. [FR-003, FR-005, SC-001, SC-004]
- [ ] T005 Port the SOMA decoder and retargeter, localized panel resources and prerequisites into the external package. Extend the plugin tests and signed packager. Exercise the neutral clip handshake with the plugin. [FR-001, FR-004, FR-006, SC-002]
- [x] T006 Remove the built-in Kimodo UI, launcher, installer, model adapter and distribution configuration after the replacement path is functional. Verify ordinary asset authoring and saved playback. [FR-002, FR-006, SC-001, SC-002]
- [x] T007 Update the accepted subsystem design, user guides and plugin README. Generate and verify Studio offline guide navigation. [FR-006]
- [ ] T008 Run the contribution profile, the staged Windows localized visual checks, reference generation, reopen/uninstall and normal runtime playback. Complete convergence and independent review. [SC-001, SC-002, SC-003, SC-004]

## Verification status

The focused Windows suite passed 20 tests, including a signed fixture worker through Ubuntu WSL, stale-file rejection, and saving validated tracks to `.animlib`. The independent plugin suite passed its four tests. The staged Studio played an existing clip without granting Kimodo access. Active-panel runtime verification needs local project consent. Reference text generation needs an authorized Hugging Face setup in Ubuntu. The latter also gates the end-to-end verification with a newly generated Kimodo clip.
