# Implementation Plan: Playground editor workspace

**Spec**: [spec.md](spec.md) (approved by the human in the project conversation on 2026-12-09) · **Date**: 2026-12-09

## Technical context

- JavaScript (ES modules, React 18) in `Editor/WebUI`; tests with `node --test`.
- The AdaWebPlayer binary is unchanged: it already supports `capture`, `focus` and `Model3DSource`. Only its JavaScript host changes: `studio-capture.js` (new, shipped by `script/export_studio_web.py`) makes `capture` wait for a frame that still holds the picture, because a WebGPU canvas reads blank once its frame is on screen.
- The checkout carries unrelated uncommitted work in the same files; edits stay small and additive.

## Design decisions

- **Open scene** is editor state (`snapshot.openScene`), never part of the project. `scenePath()` returns it,
  `portable()` removes it. A `runnable()` copy points the Player and session guests at the open scene.
  Undo/Redo reopen the scene in which the undone edit was made.
- **Project dock** is one component with Project and Console tabs; its state lives in `sessionStorage`.
  The `Assets` section of the rail shows the same browser full size.
- **Manual authoring** builds `applyOperations` batches from `agent-contract.json` defaults and commits them with
  `authoringEdit`, so each action is one validated Undo step.
- **Drawing** keeps strokes as normalized vectors, composes them over the captured frame and re-encodes it under
  the 96 KiB attachment limit.
- **Model thumbnails** use a second, off-screen `Preview` instance with a generated scene, loaded only when a model
  tile is visible and disposed when the queue is empty.

## Structure

| File (`Editor/WebUI/src`) | Responsibility |
| --- | --- |
| `scenes.js` | Scene list, open, create, startup |
| `project-files.js` | Folder tree, file kinds, search, open actions |
| `authoring-menu.js` | Object presets, component catalogue, asset placement |
| `drawing.js` | Stroke model and rendering |
| `thumbnails.js` | Preview cache and Player thumbnails |
| `ui/menu.jsx` | Shared dropdown with keyboard support |
| `ui/scene-select.jsx`, `ui/credits-chip.jsx` | Header controls |
| `ui/dock.jsx`, `ui/project-browser.jsx`, `dock.css` | Dock |
| `ui/drawing-overlay.jsx` | Annotate toolbar and canvas |

## Verification

- Unit tests per model module, written before the module.
- WebUI test suite, production build and localization check.
- Rendered check of each story in the local demo at 1280x800 and a narrow window, English and Russian.
- Independent review in a separate context.

## User documentation

"Edit by hand" sections in `Editor/Documentation/StudioWeb.md`.
