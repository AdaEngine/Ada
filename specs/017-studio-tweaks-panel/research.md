# Research

## Drag preview and one Undo step

- **Decision**: the workbench owns a pending scene preview. Preview writes replace the open document without history or autosave; ending the interaction records one history entry from the document captured before the drag. Any other scene mutation, history command or save first ends the pending preview.
- **Rationale**: scene history stores whole-document snapshots and has no coalescing.
- **Alternatives**: writing every tick floods the 100-entry history; runtime-only previews exist only for transforms.

## Which fields preview during a drag

- **Decision**: only component types the viewport updates in place (`EditorSceneLiveEdits`). Others apply on release.
- **Rationale**: any other change reloads the viewport runtime.

## Slider

- **Decision**: a themed editor-local slider with change and end callbacks, keyboard focus and arrow keys.
- **Rationale**: AdaUI `Slider` has no end callback, no keyboard focus and fixed colours. The engine stays unchanged.

## Writing values

- **Decision**: reuse `EditorSceneModel.updateField` and `updateScriptableObjectField` with the registry's field definitions.
- **Rationale**: the same validation and encoding as the Inspector.

## Colour on local lights

- **Decision**: convert the picked sRGB colour to linear for `radiance`; show radiance back as sRGB normalised by `max(peak, 1)`. When the current peak is above 1, scale the new colour to that peak.
- **Rationale**: radiance is linear and may exceed 1; FR-010 keeps brightness.

## Targets

- **Decision**: `ids`, `name` with `*` and `?` wildcards (case sensitive), or `all: true`; always limited to objects that carry the component or script.
- **Alternatives**: regular expressions are harder to review in a file.

## Agent access

- **Decision**: `editor.tweaks.list`, `editor.tweaks.save`, `editor.tweaks.remove` next to the existing scene tools, with read-only hints so plan mode allows only listing.
