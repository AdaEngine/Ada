# Feature Specification: Scene View performance

**Created** 2026-12-22 · **Status** Draft for human review · **Revision** 2

## User Scenarios & Testing

### User Story 1 - Navigate a dense valley (Priority: P1)

An artist flying over Storm Pass wants smooth motion while crossing grass patches, descending to the river and turning toward the mountains. Start from the saved editor camera. Move across several patches, turn around and stop. The image stays populated, the editor accepts input and fine details settle at rest. Test independently in Release, including a cold start and a second pass.

### User Story 2 - Inspect work at full quality (Priority: P1)

Apply Cinematic in the engine settings, select Rain, move Fog, undo and compare the bank and wheel shots with Play. Selection, handles, water, lighting, fog and object positions must agree at the same camera and resolution. Changing quality does not dirty the scene or enter undo history.

### User Story 3 - Choose a budget (Priority: P2)

In Settings > General > Graphics, choose Auto and 90 FPS, click Apply, resize the panel and reopen Studio. The selection persists locally. Switch to a 2D tab and back, run Play and export. The 3D editing preference survives without changing any of those outputs. A project with plain meshes and no reduced assets still works.

### Edge Cases

Handle camera teleports, quick reversals, rapid resize and DPI changes, exhausted memory, corrupt or missing detail, device loss, stale results after edits, tab closure and inactive windows. Keep the last valid representation during refinement. A failed initial load gets a visible diagnostic and the existing missing-asset behavior. Neither retries nor rapid edits may create unbounded work.

## Requirements

### Functional Requirements

- **FR-001** Desktop Studio offers the shared quality dropdown in Settings > General > Graphics under 3D Scene Quality. Keep the viewport toolbar unchanged. Auto is the default with selectable 60 (initial), 90 or 120 FPS. Targets are budgets, not measured rates or guarantees. Performance aims for 120 FPS at 50–75% linear resolution. Balanced aims for 60–90 at 75–100%. Cinematic fixes 100% with no extra frame cap or additional detail reduction. Auto can vary from 50–100%. Auto and Balanced recover native resolution after motion stops. Performance stays within its range.
- **FR-002** Adapt only the 3D image using sustained frame cost, bounded steps, hysteresis and pooled sizes. Exclude loading and inactive frames. Avoid degrading the image for CPU or presentation bottlenecks when scaling does not help. Keep UI, labels, gizmos and picking coordinates at physical viewport resolution. Preserve aspect and input alignment through resize, scaling and camera changes. Leave authored effects enabled.
- **FR-003** Apply saves mode and target to local, per-user engine settings and updates all open 3D editing views without a restart. Reopening any project uses the saved choice. Closing without Apply discards the draft. Never change scene data, user assets, Play, exported project settings, player, thumbnails or 2D. Isolate multiple viewports. Support keyboard navigation, dismissal, focus return, selected and disabled states, localized labels and tooltips, narrow layout and large text.
- **FR-004** Supply a small valid texture mip chain and low-detail mesh first for eligible assets. Refine visible, near and predicted needs asynchronously. Prefer supplied levels, otherwise derive and cache safe static mesh levels and mip data by content revision outside the frame loop. Preserve material boundaries, UV seams, silhouettes, bounds and editable identities. Unsupported, skinned or incompatible assets use their existing paths. Keep picking authoritative. Never rewrite originals.
- **FR-005** Bound CPU work, pending jobs, memory and per-frame GPU transfers. Deduplicate requests, retain coarse coverage during eviction and retire replaced resources after GPU completion. Prioritize visible work, cancel obsolete requests and reject stale results by scene and asset generation. Use project-authorized local sources only. A warm cache must permit reading a coarse level without decoding the entire original. Report failures and memory pressure.
- **FR-006** Integrate the shared policy in Storm Pass's custom rendering path. Break up large static landscape batches for visibility and distance decisions. Prepare the next vegetation cells ahead of travel with deterministic placement. Keep resident overlap and cheap ground cover until replacements are ready. No synchronous full cell generation on camera movement. Invalidate affected results on edits, including grass painting. Preserve authored density and detail at rest in Auto and in Cinematic.
- **FR-007** Record visible frame intervals, scene publication intervals, CPU/GPU timings where available, effective resolution, queue depth, residency and stalls in reproducible diagnostics. Report unavailable counters explicitly. Do not equate window redraws with freshly rendered scene frames.

### Key Entities

Editing preferences belong to the user. Each viewport owns its transient budget and camera history. A content revision identifies reusable detail levels. A residency request identifies a view, asset or cell, generation and desired quality. Resources may be shared across views, with independent lifetime claims.

## Success Criteria

### Measurable Outcomes

- **SC-001** Compare the unchanged Release baseline with each mode on the same RTX 4070, monitor, DPI, driver, viewport and route. Record exact dimensions. Include three warm 30-second runs with travel and reversals plus idle and cold-load samples. Report median FPS, p95/p99 frame times, frames over 33 and 50 ms, time to first populated image, peak memory and scale range. Separate detailed tracing from uninstrumented presentation measurements. Target 60 FPS with p95 at or below 16.7 ms in Auto at 60 and pursue 8.33 ms at 120 on a capable display. Report misses and their measured limiting factor, including refresh limits.
- **SC-002** After stopping for one second with a warm resident scene, Auto and Balanced reach native resolution. Compare matched frames at 8, 16, 26, 36, 46 and 58 seconds in Cinematic against the full baseline. Require no unexplained changes or missing detail. No persistent holes, flicker or oscillation through boundaries. Hits on known objects and gizmo anchors match at every scale within one display pixel.
- **SC-003** Exercise repeated loops, a teleport, cancellation, reload and low-memory eviction. Confirm bounded residency and queues, zero stale publications, no synchronous generation on a warm cell crossing and no missing geometry while refining. Verify unchanged saved scene and export settings, correct edits and undo, localized controls and fallback on a second project.

## Assumptions

The reported 40 FPS is an observation in a Debug editor. The bottleneck requires comparison with optimized Studio. No preset guarantees a rate on arbitrary hardware. A cold import may need the source once to build cached levels. The target platforms are Windows Vulkan and macOS Metal desktop Studio. Other editor hosts and runtime defaults remain unchanged.

## AdaEngine Design

Preserve the single editable scene in 057. Only the editing preview can temporarily vary detail. Cinematic is the reference for parity. Studio owns controls and preferences, AdaEngine SceneView and AdaRender own resolution and presentation, AdaAssets owns derived caches, AdaScene owns visibility and mesh detail selection. Reuse MeshLOD3DComponent and terrain residency where applicable. Keep project-specific procedural placement and camera logic in D:/Development/StormPass/Project. Back up the project before modifying it. Do not embed its assets in generic engine targets.

Global runtime scaling would alter Play. Synchronous generation during flight risks stalls. Fixed low resolution loses inspection detail. The chosen design separates these concerns and leaves nonparticipating renderers a native fallback.

Visual proposal revision 2 includes [Graphics settings](quality.png) and [narrow Russian layout](narrow.png). Follow the existing Studio settings tree and the IntelliJ IDEA separation of global and project preferences. Use Studio theme roles, bundled Material Symbols and shared dropdowns. Keep the target selector visible and disabled outside Auto, explain why and retain the last choice. Stack the two controls in narrow settings windows. Review English and Russian open, focused, selected, disabled, hover and narrow states on each supported desktop platform.

Deliver a user guide at Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneViewQuality.md linked from Sources/AdaEngine/AdaEngine.docc/AdaEngine.md and StudioWindowsPerformance.md. Verify the Settings > General > Graphics > Auto 60 to Cinematic example, describe cached detail, limitations and the independent Play settings, build DocC and check navigation and links. Verify a generic project and Storm Pass with matching cameras, run GPU regression and benchmark suites, and review rendered evidence independently.
