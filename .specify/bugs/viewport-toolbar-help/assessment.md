# Scene View action help

- **Result**: in-contract

## Reproduction
In the native 3D Scene View hover the terrain and instancing actions. The reported hover has no explanation. In wide mode the skeleton control becomes a text label that can truncate to Show. Icons lose their action colors.

## Suspected Code Paths
EditorSceneViewportView and EditorSceneToolbarButton. The latter already requests hover help but draws it inside each button. The wide skeleton button skips that path.

## Root Cause Hypothesis
Per-button content drawing outside the toolbar is vulnerable to clipping in constrained layouts. Selection also substitutes blue for the entire glyph.

## Proposed Remediation
Keep the shared button and action wiring. Present a single localized hover or focus label above the scene outside the scrolling row. Use existing theme tints, a persistent selection background and the bundled bone symbol at both widths. Verify on a Windows Storm Pass copy and cover focus/hover transitions. Update the existing Scene Authoring guide.

## Risks & Considerations
Do not intercept pointer input or change scene rendering. Check neighboring buttons, narrow layouts and disabled controls.

## Open Questions
None.
