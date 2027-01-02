# Mobile Studio startup and navigation stalls

- **Slug**: mobile-studio-stalls
- **Created**: 2026-12-27
- **Source**: user report and local Release profiling of 351e1f61e
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report and expected behavior

Mobile Studio must reach its project list after the UIKit scene connects, keep input responsive while opening a project and present the correct validated runtime on Play. The existing controls, navigation, validation, selected project, camera output and platform frame pacing are the contract.

## Reproduction

1. Build AdaEditor-iPhoneOS in Release. Launch it repeatedly on the iPhone 17 Pro simulator with iOS 26.3.1. In two of five launches, the window was still black after 12 seconds. A separate failing launch logged zero completed MainWorld updates after 16 seconds and foregrounding the process did not recover it.
2. On iPhone 16 Pro, the first instrumented MainWorld update took 5.25 seconds, including 2.92 seconds in the mobile root and 2.48 seconds in its home tabs. The trace uses unbuffered console delivery, so compare like-for-like runs and also check launches without detailed logging.
3. On the simulator, open the repository's SAGA Physics 3D fixture in Studio, wait until the workspace is visible and tap Play. Confirm the cube and floor and a SceneView update. Project opening and Play each produced a separate MainWorld update over one second. A workspace screenshot without SceneView activity covers project opening only.

## Suspected paths and evidence

- AppleEmbeddedApplication.bindDisplayLink invalidates the startup display link before its view-bound replacement has delivered an update. A black-window sample found the main thread waiting in UIKit. Confirm a live window and the handoff on device or simulator.
- MobileEditorRootView.openProject publishes reset state and navigation separately. Both scopes rebuild the root. A sampled opening attributed 778 of 861 project-button samples to Swift protocol conformance lookup. AdaUI traverses the same stored properties for state discovery and binding and repeats dynamic casts for framework-owned view types.
- MobileEditorRootView.preparePlay builds and validates synchronously during input dispatch. The mobile tool service registers editor components, and player bootstrap registers engine types. Samples show first-use protocol queries in type-name formatting and repeated UI construction. Separate safe preparation from actor-owned world and UI work.
- The lightweight cube scene also showed long fixed-step spikes inside the Box3D worker barrier. Check the actual workload before adjusting worker selection.

## Remediation and regression coverage

Keep one working display callback until a replacement is active, preserving screen moves and app suspension. Exercise repeated real launches. Reduce repeated AdaUI property discovery and unused dynamic checks while preserving binding identity, observation and environment propagation. Use a single state publication for opening a workspace. Avoid unnecessary runtime registrations or name formatting and move independent preparation away from the UI actor where the data can cross safely. Keep validation, error reporting, cancellation and ownership of the latest project intact. Do not change game timestep or the platform refresh policy.

Likely owners are AdaPlatform's AppleEmbeddedApplication and window manager, AdaUI's Graph, View, ViewModifier, ViewTuple and view nodes, AdaECS and AdaAssets registration, and the mobile editor root and project builder. Record exact paths as the profile narrows the fix. Add targeted Swift Testing checks for one-pass storage discovery and state identity, and exercise the real iOS list, workspace, Play and dismissal paths. Compare Release before and after without collecting CPU samples during the timing run.

## Risks

Changes to state identity could reset input or lose environment subscriptions. Frame sources could deliver redundant ticks or stop on screen transitions. Background builds could stall unrelated controls, deliver a stale result or change which invalid project is rejected. Measurements must distinguish wall-clock spans, nested calls, CPU samples and displayed frames.

## Follow-up reproduction during Play and Restart

After correcting input dispatch, the median peak MainWorld update on Restart still exceeded 200 ms. Three restarts in a sampled Release process attributed 134 of 141 samples under SceneViewCoordinator.bootstrapIfNeeded to linking the same built-in WESL sources on the main thread. The first Play had 65 such samples out of 105. These are sample counts within startup, not percentages of end-to-end latency. The existing per-device cache checks the compiled shader only after resolving, tokenizing and rewriting every module again.

Check the link inputs before repeating this work. Preserve the existing device boundary, entry points, feature variants and independent mutable stage wrappers. Reuse requires the exact active transitive inputs and the same resolution of item and module imports, including files that newly take precedence. Changed or unavailable inputs must still run the normal linker with its original diagnostics. The additional owners are AdaRender's BuiltinShaderCache, AdaWGSLCompiler's WESLHostCompiler and WESLLinker, and the AdaRender regression tests. Compare Restart on the same device with and without this change and rerun the serial Metal suite.

## Repeated Play sessions and integration on f7600346b

The original simulator Release grew from 264 to 318 MiB between the first and eighth Close during repeated Play, Restart and Close in one workspace. After closing, the engine recorded zero scene updates in every observation window. A separate LLDB run on the build with corrected input and WESL reuse counted six coordinator shutdowns and six coordinator deallocations in three cycles. Each scene world's render subworld was released. All six SceneView simulation worlds and all six physics worlds remained allocated after returning to the project list. The session intentionally keeps its last prepared runtime available between presentations. That does not explain the retained worlds from previous restarts.

ScenePlugin stores each SceneNavigator as a resource in its World. The navigator retains that same World for initial installation. Exercise this ownership path independently with a weak reference and the real plugin. Break the back-reference, keep the world alive during installation, and make sure a request waiting on the next post-update finishes if the owner shuts down. Do not retain a world just to finish a load. Check normal replacement, supersession, errors, shutdown, and later requests through a retained navigator. The additional owners are Sources/AdaScene/SceneNavigator.swift and Tests/AdaSceneTests/SceneNavigatorLifetimeTests.swift. Compare object lifetimes with LLDB independently of the uninstrumented timing measurements.

Integrate on f7600346b, retaining the upstream overlay test and rendering updates. The updated main reproduced the duplicate navigation stack and initial tab selection failures. Use clean and patched binaries built from the same revision for the final timings.
