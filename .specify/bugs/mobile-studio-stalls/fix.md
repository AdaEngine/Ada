# Bug Fix: Mobile Studio startup and navigation stalls

- **Slug**: mobile-studio-stalls
- **Fixed**: 2026-12-28
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

Keep the window for a connected iOS scene alive and reduce repeated work when constructing the mobile view hierarchy. Publish the workspace reset and destination together. Compile Play projects off the UI actor, validate the result before presenting it and respect cancellation. Reuse unchanged shader links on Restart and release the old world when its owner goes away.

## Deviations from Assessment

- Reassessing the black window with LLDB identified the precise failure. The process had a foreground scene with no window. The call stacks for UIWindow.setHidden(true) and UIWindow.setWindowScene(nil) led to sceneSessionsDidDiscard. UIKit delivered a discard for the same persistent identifier as a live connection. The window manager must protect the live mapping. Display link replacement and frame pacing can stay unchanged.
- The original 5.25 s first MainWorld update on device was an outlier. The same binary logged 200 ms on a later launch and 460 ms after another install with the same detailed settings. Treat these as individual engine updates. They do not measure launch to first visible frame. On the simulator, three further complete reproductions had median peak updates of 1,623 ms for project opening and 1,204 ms for Play.
- CPU samples put most of the transition cost in Swift runtime protocol checks, including resolution of concrete generic metadata, property reflection, and registration of asset and component names. On an isolated macOS fixture with 26,001 conformances and 120 nested type requests, direct metadata accessors reduced the median first traversal from 34.69 to 0.18 ms across nine starts. That figure describes the fixture only. Evaluate editor changes on actual Release binaries.
- An attempted early return for nodes with empty subscriptions lost the environment proxy of a mounted view. The two ViewProxy regressions led to removing the shortcut. Storage rebinding must preserve both state identity and the new environment.
- An intermittent Editor failure led to a [viewport concurrency assessment](viewport.md). The first sanitizer run found five races at the boundary between the UI and an active scene update. The existing single-frame rule now protects resize and resource access as well as submission.
- The macOS analyzer spent over an hour in a single large mobile view expression. Isolated SourceKit cursor requests on the original chain took about 81 seconds on this machine. Separating the home, session, composer and Play expressions and the workspace controls preserved modifier order and brought the sample for the same home symbol below two seconds in the prototype. This is a tooling measurement.
- In the second simulator profile, 151 of 560 samples in project opening went through navigation stack creation during a cached tab refresh, and 49 went through a further invalidation. The replacement tree had already constructed its selected stack. The additional refresh was reproducible in a test without the profiler.
- Profiling three restarts isolated a second source of delay. The existing per-device shader cache compared the compiled inputs only after linking all WESL modules. Repeated links accounted for 134 of 141 samples within the main-thread scene bootstrap. The cache now checks the same active sources and import decisions before repeating that work.
- The standalone scheduling fix stopped updates after Close. Repeated Play sessions still retained their main worlds on both the base and candidate builds. LLDB on clean f7600346b counted six simulation worlds, six navigators, six physics worlds and six native Box3D schedulers remaining after three Play, Restart and Close cycles. Both the viewport coordinators and the render subworlds were released. A plugin-level test reproduced the ownership cycle without the renderer.

## Changes

| File | Change |
| --- | --- |
| Sources/AdaPlatform/Apple/AppleEmbedded/AppleEmbeddedWindowManager+Scenes.swift | Preserve connected scenes when an obsolete discard arrives. Leave the existing disconnected cleanup intact. |
| Sources/AdaUI/DSL/Graph.swift and View.swift | Discover stored properties once and allocate the state container on the first binding. Keep explicit containers for rebinding. |
| Sources/AdaUI/DSL/ViewTuple.swift and Group.swift | Let each child resolve its properties during construction, including forwarding list bodies. |
| Sources/AdaUI/DSL/Nodes/ViewNode.swift | Reuse an empty discovery only for the incoming value that was inspected. Clear that fact on content replacement. A builder returning a different view cannot transfer it. Structural wrappers delegate bindings to their children. Keep the normal path for views with properties and unknown inputs. |
| Sources/AdaUI/DSL/TabContainer.swift | Use the existing content proxy during initialization, then build the tab style once with a live weak selection callback. Reconcile a compatible selected navigation stack directly against the incoming stack. Its update already rebuilds the destination. Retain the normal path for a different selection, changed structure or other content. |
| Sources/AdaUI/DSL/ViewModifier.swift and Modifiers/TransformViewEnvironmentModifier.swift | Use direct node construction for node-backed modifiers, read stored values directly and remove the unused copy of the input from environment transforms. |
| Editor/Sources/AdaEditor/UI/Mobile/MobileEditorRootView.swift | Reset the workspace and push its destination in the same animated transaction. Keep the existing cover order and control hierarchy while giving the type checker smaller expressions. |
| Editor/Sources/AdaEditor/UI/Mobile/MobileEditorPlayPreparation.swift and MobileAdaScriptProjectService.swift | Own the in-flight task, cancel superseded work, forward caller cancellation and await preparation. Recheck the foreground workspace before presenting or reporting an error. |
| Editor/Sources/AdaEditor/Agent/EditorMobileAgentToolService.swift | Run file traversal, source analysis, compilation and startup scene preparation on the concurrent executor. Keep scene installation and project-wide validation together on the main actor because the loader uses shared runtime registrations. Await actual Play preparation before reporting success. Reuse the validated artifact for the eight-frame simulation and validate the full scene list once when no individual path was requested. |
| Editor/Sources/AdaEditor/Agent/EditorCloudToolHost.swift | Await the same asynchronous build on mobile cloud turns. Preserve the desktop tool path. |
| Sources/AdaEngine/SceneView/SceneViewCoordinator.swift | Check standalone frame ownership before accessing the scene. Retain the latest requested size and any incoming events. Stop scheduling immediately on close and release the world when the accepted update ends. |
| Sources/AdaScene/SceneNavigator.swift | Hold a weak reference back to the world that owns the resource. Register the waiter while its owner is alive and give exactly one of installation, load failure, supersession or owner teardown the right to resume it. The post-update system cancels outstanding requests when the world disappears. |
| Sources/AdaRender/Shaders/BuiltinShaderCache.swift and WESLShaderModule.swift | Keep a bounded link cache per rendering device. Resolve the same engine dependency roots on hits and misses. Perform file I/O and linking outside the cache lock and continue returning independent mutable stage wrappers. |
| Sources/AdaWGSLCompiler/WESLHostCompiler.swift and WESLLinker.swift | Verify the entry module, features, all active imported files and their UTF-8 bytes before reusing a link. Check whether a newly created module now shadows an imported item and preserve WESL precedence over WGSL. |
| Sources/AdaUI/Plugins/ViewportUIOverlayPlugin.swift | Resolve the overlay window during scene setup so keyboard traversal and button activation can keep their order without reading a busy world. |
| Sources/AdaInput/InputManager.swift | Expose a package-only release action holding the pointer owner and a weak driver so the UI can release the native cursor without reading a busy world. |
| Editor/Sources/AdaEditor/UI/Editor/EditorSceneViewportModel.swift and EditorSceneViewportView.swift | Cancel the temporary presentation pause before waiting for world access. Restore the camera and remove viewport entities at a safe point. Cancel obsolete cleanup when reopening or reconnecting. |
| Editor/Package.swift and Editor/Package.resolved | Select direct metadata accessors for the iOS Release executable. Refresh the manifest hash while preserving the original dependency pins. |
| Editor/Sources/AdaEditor/EditorComponentRegistry.swift | Obtain the same qualified scene keys without asking the Swift runtime to format debug descriptions of metatypes. Share the NoFrustumCulling key between registration and decoding. |
| Sources/AdaApp/AppBuilder.swift and Sources/AdaEngine/DefaultPlugins.swift | Key the ordered default set by type identity. Preserve qualified string identifiers at the plugin API boundary. |
| Sources/AdaAssets/AssetsManager.swift, Sources/AdaECS/Component/ComponentReflection.swift and Sources/AdaEngineMacros/ComponentMacro.swift | Obtain qualified names directly and reuse cached component names. Preserve display names, serialized keys, constructor descriptors and required component names. |

## Tests Added or Updated

- Tests/AdaUITests/ViewStorageDiscoveryTests.swift observes actual reflection, writes state and reconciles replacement views across direct, list, tuple, group and forwarded construction. It also checks a terminal native control and a replacement with no wrappers.
- Tests/AdaUITests/TabContainerTests.swift counts style construction, invokes the first selection callback, checks navigation destination evaluation and verifies identity after popping back to the project list.
- Editor/Tests/AdaEditorTests/EditorMobileAgentToolTests.swift exercises a cancelled Play command followed by a retry. A cancelled validation must leave no successful build or simulation entry.
- Editor/Tests/AdaEditorTests/MobileEditorSceneValidationTests.swift covers saved component keys, an invalid secondary scene, repair, supersession, cancellation and retry.
- Tests/AdaEngineTests/RuntimeRegistrationTests.swift checks the identity of generic plugins, replacement order, removal and asset lookup using existing keys.
- Tests/AdaEngineTests/SceneViewStandaloneSchedulingTests.swift holds an update open and checks that camera dimensions and world ownership remain stable until it finishes.
- Tests/AdaEngineTests/SceneViewUIOverlayTests.swift presses Enter and moves focus before the accepted update returns. The button must fire once and gameplay must receive neither the press nor the release.
- Editor/Tests/AdaEditorTests/EditorViewportTeardownTests.swift exercises closing a busy scene, reopening the pane and attaching a replacement world.
- Editor/Tests/AdaEditorTests/EditorFoldableTests.swift waits for the previous update to release the scene before counting the next one and verifies the applied display layout.
- Tests/AdaRenderTests/BuiltinShaderLinkTests.swift counts calls to the real linker with two feature sets. It edits an indirect dependency without changing its size or timestamp, adds a preferred module and a shadowing import, then checks error recovery.
- Tests/AdaSceneTests/SceneNavigatorLifetimeTests.swift exercises the actual scene plugin and a separate world-owned resource. It checks teardown while an asynchronous loader is suspended and while a replacement is awaiting the post-update frame. Supersession still finishes the displaced request.

## Local Verification

The initial AdaUI tests demonstrated two or three mirror reads per child and passed with one. The tab test recorded two style constructions and an inert first callback. It passed with one construction and a working first callback. The cancelled Play command incorrectly called the presenter and reported success before the change. The link test observed nine links where five were needed and passed after the change. On f7600346b the lifetime and tab reproduction recorded 12 failed expectations before the fix. All six tests then passed, including a separate refactor pass. See [verification](test.md) for the application measurements.
