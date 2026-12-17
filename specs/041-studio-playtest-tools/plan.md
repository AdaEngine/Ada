# Implementation Plan · Studio Playtest Tools

Work item `041-studio-playtest-tools` · 2026-12-17 · [Approved specification](spec.md)

## Summary

Use one desktop playtest tool surface in the Studio scene viewport and the separate AdaScript player. Keep simulation controls, game statistics, picking and native window changes under the session that owns their game. The Windows child sends Inspector selections on the existing local channel and renders its own toolbar. The editor's Performance action is enabled only with a registered session target.

## Technical Context

- Swift 6.2 language mode. AdaEditor is a separate Swift package depending on the root engine package.
- AdaUI owns both desktop player toolbars. AdaApp and AdaECS own simulation time, AdaInput owns held controls, and AdaRender owns issued draw instrumentation.
- Windows uses the isolated child. macOS and Linux use local in-process hosted windows. Full Screen and Maximized are shown as separate items only where they are distinct. Mobile, browser and exported game paths keep their existing contracts.
- Storage is in-memory and scoped to the current run. Render counts travel through synchronized frame state. Game world and UI mutations stay main-actor isolated. Native reads follow the existing window manager and render frame boundaries.
- Samples are demand-driven, coalesced at the UI boundary and versioned by session. No per-frame Windows IPC, image readback, forced GPU synchronization, or hot-path work for closed panels.

## Constitution Check

The approved specification covers both user entry points and the updated visual. Tests use actual Swift test targets and the real scheduler, picking geometry, and render encoding where supported. The validation and independent review requirements apply to the code, live staged desktop UI and user guide.

## Project Structure and Sequencing

1. In parallel, implement the clock/input boundary in AdaApp, AdaECS and AdaInput, runtime picking and frame presentation adapters in AdaEditor/AdaUI, and render statistics in AdaRender. These paths can be tested independently. See [research](research.md) and [state](data-model.md).
2. Wire the shared AdaEditor controls into `EditorSceneViewportView` and `EditorAdaScriptProjectRuntimeView`. Drive Inspector updates through `EditorGameWindowControls` and its Windows selection callback. Both hosts use the same toolbar, selection overlay and Stats UI. Preserve offscreen runtime calls and the legacy standalone exported diagnostics overlay.
3. Use Studio's shared button and dropdown behavior. Add a contrast-safe accent role and a single segmented group. Localize both catalogs and retain discovery through the narrow toolbar overflow. In the native player, validate the size before applying it and remember the observed windowed dimensions before entering full screen.
4. Deliver [the validation walkthrough](quickstart.md) and the authored DocC guide with Studio navigation and offline snapshot. Confirm the [player contract](contracts/player-controls.md) through the production play routes.

## Acceptance Evidence

Run filtered Swift Testing regressions for game timing and input, picking, Stats samples and native control state. Verify changes in staged Ada Studio on the desktop hosts and check modal and capture behavior with focused and inactive windows. Run native GPU validation because the render encoder changes. Run localization catalog coverage and offline documentation verification. Record the results against the task scope with the contribution runner, run convergence against the approved design, and send the final code and evidence to a separate reviewer.
