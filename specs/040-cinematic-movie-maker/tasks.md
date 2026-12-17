# Tasks · Cinematic Movie Maker

## Shared prerequisites

- [x] T001 Record the approved design and rendered proposal, register files and configure Ada validation for specs/040-cinematic-movie-maker.
- [x] T002 Record Red, Green and Refactor for fractional audio in Tests/AdaEngineTests/MovieMakerTests.swift and Sources/AdaEngine/MovieMaker.

## US1 Stage a shot

- [x] T003 Add and test the versioned scene sequence, bindings, camera interpolation and cues in EditorCinematicSequence.swift and CinematicSequenceTests.swift.
- [x] T004 Connect the sequence to scene runtime and the native Animator via EditorMovieMakerRuntime.swift, EditorCinematicPanel.swift and EditorViewModel+MovieMaker.swift. Preserve old animation tools and support preview, key edits, undo and reopen.
- [ ] T005 Apply the scoped toolbar grouping and icon weight in EditorTopToolbar.swift, EditorToolbarRegions.swift, EditorSceneViewportControls.swift and EditorSceneToolbarButton.swift. Verify visible states, narrow layout, and localization.

## US2 Render a playable take

- [x] T006 Add project profiles through ProjectSystem.swift, EditorSettingsWindow.swift and EditorSettingsTree.swift. Test legacy projects and project round trips.
- [ ] T007 Integrate preflight, capture, encoding and output validation in EditorMovieMakerModel.swift and EditorMovieEncoder.swift. Test formats, failure, progress, cancellation and repeated destinations. Record 4K and timing evidence.

## US3 Automate the workflow

- [x] T008 Add sequence and render automation to EditorCLIWorkspace.swift, EditorAgentWorkspaceMCPTools.swift and the shared movie model. Check revision and job isolation.

## Release evidence

- [ ] T009 Update StudioMovieMaker.md, MovieMakerGuide.md and StudioCLI.md, including the verified fixture. Verify DocC and bundled help.
- [ ] T010 Converge on FR-001–008 and SC-001–004. Review Windows, macOS and Linux rendered checks, runner evidence and independent verdict.

## Phase 1: Convergence

- [ ] T011 Measure render submission and completion, GPU readback, and PNG/WAV writes separately on the same 4K/60 fixture per SC-002 (partial). Windows evidence covers combined capture time, encoding time, disk use, output metadata and cue alignment.
- [ ] T012 Finish the native Windows interaction matrix and run the same visual checks on macOS and Linux per SC-004 (partial). The staged Windows app has timeline, keyboard time entry, persistent toolbar state, settings and job-status evidence. English and Russian are covered by mounted settings tests.
- [ ] T013 Run the complete GPU validator with the pinned Swift toolchain and generate the DocC archive on a supported host per plan: AdaEngine Validation (partial). Focused Vulkan tests and the offline guide checks passed. WSL lacks Swift and native Windows DocC reports invalid file names.
