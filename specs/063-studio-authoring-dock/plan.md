# Implementation plan for 063
[Approved revision 1](spec.md) · Desktop Ada Studio · Swift 6.2 and AdaUI

## Technical context and research
Reuse the Editor workspace bottom split, document viewport state, Inspector and cinematic editing commands. Keep source assets, schemas, undo history and engine rendering intact. Read local previews off the UI path. The model palette is empty until a project supplies models. No species or project names in editor behavior.

## Delivery
1. FR-01/02. Test scene changes, then route the terrain toolbar and inspector through the same desktop dock as Animation and Output. Stop strokes and previews on exit.
2. FR-03/04/07/08. Present an adaptive model strip and brush groups in EditorTerrainDockPanel. Use shared buttons, enum fields, theme and numeric drafts. Check local preview identity, fallback, cancellation and locale.
3. FR-05/06/07/08. Use one time projection in EditorCinematicPanel for shots, keys, scrubbing and zoom. Share selection with the camera Inspector and retain exact pose data.
4. Verify the three [scenarios](quickstart.md) in the editor test target and staged Windows and macOS distributions, including compact Russian layouts. Update SceneAuthoring3D, verify DocC and offline navigation and test an ordinary project. Run contribution gates and independent review.

## Constitution check
Approval recorded against the reviewed revision. No new runtime or dependency. Use Swift Testing against the production model before changing behavior. Preserve preexisting edits, record blocked platform evidence, require independent review.
