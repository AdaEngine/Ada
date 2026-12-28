# Bug Verification: Mobile Studio startup and navigation stalls

- **Slug**: mobile-studio-stalls
- **Tested**: 2026-12-28
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Summary

Opening a project and entering Play were separate stalls. The first recordings and development checks used 351e1f61e. The final integration base is f7600346b, including the updated glass renderer and its tests. In all iOS comparisons the fixture is the repository's SAGA Physics 3D project with a single local project identifier. The executable was built in arm64 Release mode and verified by UUID after each install.

## Checks on 351e1f61e during development

| Check | Command or action | Result | Notes |
| --- | --- | --- | --- |
| Original reproduction | Launch Release on iPhone 17 Pro simulator and open SAGA Physics 3D | Reproduced | Two of five launches still showed black at 12 s. Three complete flows showed separate opening and Play stalls. |
| State discovery | Swift Testing, ViewStorageDiscoveryTests | Pass | Direct, list and tuple children each had one reflection pass. State survived reconciliation. |
| Tab and storage construction | Swift Testing, TabContainerTests/initialTabBarIsBuiltOnceWithLiveSelection and ViewStorageDiscoveryTests | Pass | Four tests passed after four failing assertions on the earlier implementation. |
| UI suite | Swift Testing, AdaUITests | Pass | 816 tests in 127 suites, including environment proxy updates and navigation after tab style changes. |
| Cancellation | Swift Testing, EditorMobileAgentToolTests/cancelledPlayCannotPresent | Pass | Before the fix a cancelled command called the presenter and reported success. Cancellation and retry now pass. |
| Project validation | Swift Testing, mobile tools, scenes, runtime, cloud host and chat | Pass | 62 tests in nine suites cover real project files, failed scene loading, repair, supersession and simulation. |
| Registration | Swift Testing, RuntimeRegistrationTests, PluginLoadingTests, ComponentReflectionTests, RuntimeComponentConstructorTests, AssetsManagerTests and Physics3DTests | Pass | 28 tests in six suites. |
| Engine regression suite | swift test --skip-build --no-parallel using the engine test scratch directory | Pass | 3,856 tests in 692 suites. |
| Standalone frame ownership | Swift Testing, SceneViewStandaloneSchedulingTests/suspendedFrame | Pass | Prior to the change a camera grew from 64 to 128 pixels before a suspended frame finished. Closing the viewport cleared the world while its update still ran. Both cases now pass. |
| Scheduling and input | Swift Testing, viewport, input, AdaUI, registration and asset tests | Pass | 885 tests in 138 suites. |
| Thread Sanitizer | EditorFoldableTests/adaptiveContainerKeepsOneRuntimeAcrossLayoutChanges, EditorWorkbenchSplitTests/codeAndScene, EditorWorkbenchSplitTests/retainedScenePresentation and EditorViewportTeardownTests | Pass | Five reports before the fix. All five tests completed without a reported race after the frame-boundary changes and again after the tab reuse change. |
| Focused input | SceneViewUIOverlayTests/activationBeforeFocusChange | Pass | The intermediate fix lost the activation and leaked Enter to gameplay. Both checks passed after the change and after refactoring. The 861-test UI, viewport and pointer run also passed. |
| Native controls | ViewStorageDiscoveryTests, UIViewRepresentableInteractionTests and TabContainerTests | Pass | 22 tests including list forwarding to a native terminal view, observation and selection. |
| Component keys and tools | MobileEditorSceneValidationTests and EditorMobileAgentToolTests with Thread Sanitizer | Pass | 18 tests. Existing saved keys decode and match the original qualified Swift names. |
| Stateless reconciliation | ViewStorageDiscoveryTests/reconciliationReusesTheDiscoveryMadeForTheReplacementValue | Pass | The intermediate implementation inspected the same replacement twice. The final implementation inspected it once. |
| Navigation stack reuse | TabContainerTests/activeTabReconcilesTheIncomingNavigationStackOnce | Pass | Reconciliation previously built an extra stack and evaluated the destination three times. It now reuses the incoming stack as the update source, evaluates the mounted destination once and retains the project list node on return. |
| Combined engine checks | AdaUI, standalone scheduling, viewport, keyboard, pointer capture, asset and registration suites | Pass | 898 tests in 139 suites after the tab reconciliation change. |
| Editor regression suite | macOS Swift Testing in a clean environment with a short temporary directory | Pass | 2,239 tests in 395 suites. Both the clean base and the candidate previously saw the same debugger transport error. The real debugger launch test passed without changing it or the debugger. |
| Foldable layout | EditorFoldableTests/adaptiveContainerKeepsOneRuntimeAcrossLayoutChanges with Thread Sanitizer | Pass | Both camera modes passed the synchronized test and four fresh repetitions. The previous timing assumption failed in each of four fresh processes. |
| Integration on f7600346b | Apply the same changes to a separate checkout retaining the upstream glass test | Pass | 900 engine tests in 139 suites and 50 Editor tests in eight suites. Local package overrides were used for the Editor build. |
| Rendered viewport controls | SceneViewUIOverlayTests with ADAENGINE_VIEWPORT_OVERLAY_GPU=1 and Metal | Pass | The main comparison build ran 10 tests. Integration ran 11 including the added glass test. Both exercised keyboard activation, texture capture and input. |
| Metal regression suite | script/validate_gpu.sh, Swift 6.3.2 and SAGA Metal | Pass on repeat | After the other GPU validation process stopped, the full run completed all 518 tests in 92 suites in 549 s. Earlier runs had intermittent failures in temporal lighting and path tracing. No thresholds were changed. |
| Lighting comparison | Four lighting tests in alternating processes on the unmodified base and the candidate | Pass on repeat | The moving point light assertion also failed on 351e1f61e. Each version then passed all four cases in three fresh processes with identical dependency pins. |
| Path tracing comparison | portableHistorySurvivesMotionButRestartsWhenALightChanges in alternating processes | Pass on repeat | Three fresh runs on 351e1f61e and three on the candidate passed. The earlier full-suite failure did not reproduce in isolation. |
| WESL dependency graph | BuiltinShaderLinkTests/reusesExactActiveInputsAcrossWorlds | Pass | A second identical load invoked the real linker twice before the fix. Reuse now works with reordered and duplicate flags, an edited indirect dependency, an overriding WESL file, an import shadow and recovery from an invalid source. |
| Metal with link reuse | script/validate_gpu.sh, Swift 6.3.2 and SAGA Metal | Pass | 518 tests in 92 suites, including compiled stage sharing with independent mutable wrappers. |
| Simulator at intermediate revisions | iPhone 17 Pro simulator, iOS 26.3.1 | Pass | The navigation build passed six launch checks including three obsolete session discards for a live scene. The link reuse build passed four further launches and two complete flows. Both showed the red cube, floor and workspace after closing. |
| Tablet shell | iPad Pro 11-inch M5 simulator, iOS 26.3.1 | Pass | The Studio designer and its existing document were visible. This exercises the tablet shell at startup. |

## Integration on f7600346b

| Check | Command or action | Result | Notes |
| --- | --- | --- | --- |
| Baseline | Build clean Release for the iPhone 17 Pro simulator | Pass | Verified all thirty pinned dependency checkouts, source files and the installed executable. The two regression test files and assessment were the only additions outside the original source at this point. |
| Lifetime and tab regressions | SceneNavigatorLifetimeTests plus initialTabBarIsBuiltOnceWithLiveSelection and activeTabReconcilesTheIncomingNavigationStackOnce | Pass | Six tests in two suites. The original source produced twelve failed expectations. All six tests passed after implementation and again after refactoring. The navigator releases unrelated resources and resolves both a suspended load and a pending installation when the world exits. |
| Baseline memory | Eight Play, Restart and Close cycles in one workspace | Reproduced | Physical footprint after the first Close was 263.8 MiB. After the eighth it was 314.8 MiB. No scene updates ran in the eight two-second windows after Close. |
| Baseline ownership | Separate LLDB run through three Play, Restart and Close cycles | Reproduced | All six coordinators and all six render worlds were released. None of the six simulation worlds, navigators, physics worlds or Box3D schedulers were released. A separate stack sample after Play and three restarts still counted twenty Box3D worker threads at the project list. |
| Wider regression checks | macOS Swift Testing covering navigation, scheduling, registration, UI, input and shader linking | Pass | An intermediate attempt bound a required resource before the scheduler could inspect a system in an empty world. The existing sceneReplacementReservesExclusiveWorldAccess test reproduced the crash. Restoring deferred query binding and using a weak teardown observer fixed it. All 927 tests in 148 suites then passed, including the six regression tests. |

## Output Excerpts

The original cancelled command recorded one invocation where zero were expected. Retrying recorded two total invocations where one was expected. A separate cancelled agent validation published a successful build before recording a cancellation in the simulation. The updated command exits without publishing either event.

## Residual Risks

The engine probe records nested wall-clock spans on an opt-in monotonic timeline. It does not record display presentation or GPU timestamps. OS and device caches affect first-use timings. Compare identical scenarios and separate process launches from steady-state samples. The cause of the intermittent lighting and path tracing failures remains unconfirmed. Of the individual assertions that failed, only movingPointLight also failed in a control run on the original code.

## Recommendation

Verification stopped at the user's request. The measured iOS improvements belong to the development builds on 351e1f61e. The updated f7600346b source passed the focused macOS checks. The final iOS rebuild, repeated device lifetime measurements, sanitizer rerun and complete contributor validation remain open. No new physical-device timing is available.
