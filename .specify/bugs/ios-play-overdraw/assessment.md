# Covered editor work during fullscreen mobile Play

- **Slug**: ios-play-overdraw
- **Created**: 2026-12-31
- **Source**: user request and attached iPhone 16 Pro trace, Studio QA 2026123108
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report and symptom

The user asked to update main and sustain at least 60 FPS. During Jetwake's opening 45 seconds in Play the iPhone showed 1,203 frames (26.73 FPS). The editor and game share a window. An opaque presentation completely hides the retained workspace. Its editing camera and background draw commands are still eligible on every frame. Fullscreen Play must preserve the workspace while keeping the game responsive.

## Reproduction

1. Open a 3D project in the mobile scene workspace and play it fullscreen. Observe the settled editor, game and display cadence without HUD or recording.
2. In AdaUI mount a preview that opts out of inactive updates. Put a fully opaque fullscreen player over it. Inspect the preview ticks, texture reads, and input cancellation during presentation, after settling and on dismissal.
3. Compare the same Jetwake flight before and after the fix on iOS, including GPU cost, memory, picture and control checks. Measure the fresh 192ae6235 baseline separately from the earlier trace.

## Code paths and hypothesis

- MobileEditorRootView.playPresentation places MobileEditorPlayScreen over the live workspace. The player supplies an opaque full background.
- FullScreenCoverNode.draw renders the entire content before the cover, and update walks both trees. OffscreenViewportNode.update checks window activity. An active but obscured preview continues scheduling its SceneViewCoordinator and hosted world. The editing frame-reuse guard in EditorSceneViewportView is Windows-only.
- SceneViewCoordinator.setRenderingEnabled already suspends a hosted subworld and retains its state. Test and reuse this path.

High confidence in redundant work. Other potential costs include nested camera upscales, mobile 3D attachment bandwidth, and Metal pass encoding. Attribute them independently before changing those paths.

## Remediation and risks

Let the mobile player identify the one opaque presentation through internal SPI. Once fully covered, skip backdrop drawing and suspend opted-in editing viewports. Maintain update and input semantics of ordinary covers, transparent or transitioning overlays, running games, and other windows. Resume the same viewport and preserve the camera and selection. Avoid rebuilding the workspace, changing authored assets, or bypassing thermal limits.

Cover these cases in Tests/AdaUITests/PresentationTransitionTests.swift and repeat device lifecycle checks. Report hardware and tool limits. Keep runtime policy and any extra renderer findings in the fix record.

## Baseline build finding

Both Xcode 27.2 Release for iPhone and the pinned Swift 6.3.2 host build stopped at Query.swift:345 with MemberImportVisibility on 192ae6235. The control added only the direct AdaUtils import. Upstream #362 (05b07f0fb) restored exactly that import during testing. The control therefore matches main. The later query cursor optimization is independent of the import.

## Additional confirmed path in Metal submission

After the covered viewport stops, the first build reaches nearly 60 FPS for 30 seconds from Fair, then thermally throttles. The Jetwake forward pass trace on the instrumented build (saga111, seconds 3–14 after Play) has 336 commands with exactly 47 indexed draws, of which 44 share two groups. Each command starts five render encoders. Model3DDrawPass rejects even a plain opaque material with a read-only normal map. Read-only base color and roughness textures are already permitted. SAGA checks attachment aliases, texture access, resource state, query, resolve and draw order for every candidate.

Test removing that one blanket exclusion only for ordinary opaque forward shading. Preserve the existing conservative handling of motion, wireframe, decals, height maps, graph materials, alpha and terrain. Compare an actual SAGA trace and GPU golden output on the pinned backend, and check the same device scene. The pass intervals in the trace overlap. Never sum them as a frame duration. Do not change any work submission order, textures, animation or asset detail.

## Display and viewport cost

The full-size offscreen 3D game bypasses the window's spatial scale. Studio applies that scale to its 2D composite and pays for a second pass instead. On the iPhone 16 Pro, rendering the same 603 × 1128 game target with the existing composite sustained 47.1 FPS versus 57.8 with a native 2D host. Both experiments started at Fair. The original 1206 × 2256 offscreen workload still crosses Serious on sustained runs.

Test direct iPhone UI presentation and a reduced render density specifically for default perspective gameplay. Preserve the viewport in points, controls, 2D and pixel-perfect projects, explicit project settings, camera-less scenes, non-phone hosts, export and thermal pacing. Verify device output, playback and sharpness before accepting a scale.
