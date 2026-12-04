# Tasks

- [x] T001 Record the model viewport bounds regression through the real document entry point. [FR-001, SC-001]
- [x] T002 Implement flush preview layout and anchored scene placement with existing eligibility. [FR-001, FR-002, FR-004, FR-005]
- [x] T003 Update hierarchy filters and modifiers using shared AdaUI controls and localization. Size custom Android menu rows for touch. [FR-003, FR-004, FR-005]
- [x] T004 Update the user guide, durable design and offline documentation. Verify the rigged-model example. [SC-002]
- [ ] T005 Run Windows tests and staged Studio acceptance. Capture normal and narrow English and Russian layouts. Record contribution checks and independent review. [SC-001, SC-002, SC-003]

## Runtime evidence

Windows Standalone exercised the joined filter and the compact dropdown with keyboard selection, both camera commands, disabled scene placement, direct placement into one scene, destination selection and Escape dismissal with two open scenes, and both modifier menu commands. TestHumanoid and a derived three-joint fixture produced saved FABRIK and Two-bone IK resources. The targeted Windows suite passed 18 tests. Windows Release opened the project and its bundled CLI validated the project. Strict lint passed for all changed Swift files. The broad editor test run exited during `nativeCurveFieldsCommitOneUndoAndShareTheirPayloadWithTheAgentAndRealToolVM`. The standard contribution build and analyzer remain blocked by SwiftTerm setup. Android runtime rendering remains unverified.
