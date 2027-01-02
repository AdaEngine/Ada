# Mobile Scene viewport and Properties panel

- **Result**: in-contract

## Reproduction

Open a project that has an empty editable scene in the open iPhone Duo layout. Observe the 2D viewport toolbar. Open Inspector before selecting a scene object. The direct 3D action is absent and the panel shows a single instruction at the top. The report includes both screens. Compare the selected Properties panel with the approved 078 landscape reference.

## Cause

`EditorSceneViewportView` uses `MobileSceneControls` on phones and exposes the shared mode action only when the options toolbar is open. The mobile panel uses the desktop Inspector label. `MobileEditorTransformInspector` gives the empty instruction the same top-aligned scrolling layout as the fields and uses the desktop numeric field appearance.

## Remedy

Expose the existing viewport mode command as a 44-point action next to Play. Match the 078 Properties tab and transform fields with Studio typography, semantic colors and inset axis badges. Center the no-selection message and provide an action that returns to the scene hierarchy. This is a presentation correction to the existing viewport modes, hierarchy and transform editor.

## Verification

Exercise 2D to 3D and back on an empty scene and confirm the scene document is unchanged. Check the no-selection action and the selected Properties fields. Inspect narrow and expanded layouts in Russian and English.
