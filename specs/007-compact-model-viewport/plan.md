# Implementation Plan — Compact Model Viewport

**Approved design** [spec.md](spec.md)

Remove the asset-only outer layout from `EditorModelAssetPreview` and move scene placement to the toolbar already owned by `EditorAnimationModelWorkspace`. Supply the action only from the model document entry point. Keep the existing model, clip, graph and destination-scene checks. Use AdaUI's anchored context menu for multiple scenes, with stable scene IDs and a fresh eligibility check when invoking a command.

Keep one preview for all shared animation workspaces. Put both camera framing actions in the toolbar and disable selection framing until relevant geometry is selected. Let the icon strip scroll independently on narrow workbenches so scene placement stays reachable. Use the existing native panel edges and controls. Give this shared workbench's 3D view a flush treatment and turn off its persistent gesture banner while retaining the other preview callers' defaults.

Use the existing compact enum field when the Model panel cannot fit the joined filter. Keep the filter's persistent selection, hierarchy search, row icons and selection model. Replace the modifier creation buttons with the existing command menu next to the Inspector entry, retaining access to the current list and using animation-specific localization. Size Android's custom menu rows for touch and keep the system menu on iOS and visionOS.

## Validation and documentation

- Add one real loaded model workbench layout regression in `EditorAnimationWorkspaceTests.swift`. Record the original bounds failure, then run the unchanged regression against the fix. Run the existing animation-library and workspace tests. Exercise scene placement and solver commands in staged Studio.
- Stage Windows Standalone and exercise a temporary project containing a rigged GLB and writable scenes. Capture English and Russian at normal and narrow sizes. Check both framing actions, active filter, modifiers, menu dismissal, capture bounds, and zero/one/multiple target scenes. Retain generated evidence under a task-owned build directory.
- Update the relevant Model panel sections of the existing animation design and [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md). The editor guide already links to this article. Regenerate and check the offline catalog. Use the same rigged GLB and writable scene to verify the guide example.
- Run the Ada contribution runner and independent review. Identify unavailable platforms explicitly.
