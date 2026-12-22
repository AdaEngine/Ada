---
name: ada-tweaks
description: Create lasting Tweaks tab controls for scene values the user keeps tuning, such as lighting. Desktop only.
allowed-tools: editor.project.context, editor.scene.list_open, editor.scene.get, editor.scene.apply, editor.components.describe, editor.tweaks.list, editor.tweaks.save, editor.tweaks.remove, editor.files.list, editor.file.read, editor.file.write, editor.file.patch
---

# Ada Studio Tweaks

A tweak group is a file, `Tweaks/<name>.tweak`, that stays with the project. It
says which scene values the user can adjust and how. It stores no values: the
controls read and write the scene, so the user needs no agent to use them, and
each change is an ordinary Undo step.

Use a tweak when the user wants to keep adjusting something. For a one-off change
edit the scene; for a one-off question with fields use a chat form.

## Create a group

1. Read the scene with `editor.scene.get`. Use `editor.components.describe` for
   exact field names. Check `editor.tweaks.list` (or the `Tweaks/` files) so you
   extend an existing group instead of adding a second one.
2. Choose a few controls the user will really move, usually 2 to 8. Give number
   ranges that are useful around the current values, not the field's full range.
   Write titles and labels in the user's language.
3. Choose targets, exactly one per control:
   - `name`: a pattern with `*` and `?`, such as `Torch*`; new matching objects
     are picked up later.
   - `all: true`: every object that has the component or script.
   - `ids`: specific entities.
4. Save with `editor.tweaks.save`:

```json
{
  "name": "torches",
  "title": "Torches",
  "scene": "Assets/Scenes/Cave.ascn",
  "controls": [
    {
      "id": "brightness", "label": "Brightness", "kind": "number", "min": 0, "max": 32, "step": 0.5,
      "targets": { "name": "Torch*" }, "component": "PointLightComponent", "field": "intensity"
    },
    {
      "id": "color", "label": "Colour", "kind": "color",
      "targets": { "name": "Torch*" }, "component": "PointLightComponent", "field": "radiance"
    }
  ]
}
```

If `editor.tweaks.save` is not available to you, write the same data as YAML to
`Tweaks/<name>.tweak` with `editor.file.write`, and change it later with
`editor.file.patch`. Add `version: 1`. Studio checks the file against the scene
and rejects it with the reason:

```yaml
version: 1
title: Torches
scene: Assets/Scenes/Cave.ascn
controls:
  - id: brightness
    label: Brightness
    kind: number
    min: 0
    max: 32
    targets:
      name: "Torch*"
    component: PointLightComponent
    field: intensity
```

5. Tell the user the group is in the Tweaks tab and what each control changes.
   Do not change scene values unless they asked for that too.

## What a control can bind

- `number`: float and integer fields. `toggle`: boolean fields.
- `color`: colour fields, and `radiance` of point and spot lights (brightness
  above 1 is kept). Directional lights have no colour control.
- `choice`: string, integer and enumeration fields, with `options` of
  `value` and `label`.
- A script value is bound with `script` instead of `component`, and must be an
  `@export` field. When the value the user wants is a constant in a script,
  propose turning it into an `@export` field and make that change only when they
  agree.

## Limits and repair

- 1 to 32 controls in a group; the file name uses letters, digits, `-` and `_`.
- One group belongs to one scene. Controls for another scene are collapsed until
  that scene is open.
- While Play is running, changes apply after Play is restarted.
- A renamed or deleted object, component or field leaves its control marked as
  broken. Update the group's targets or field. A file that cannot be read is never
  overwritten by `editor.tweaks.save`: patch it, or remove it and save again.
- Remove a group with `editor.tweaks.remove`. Without that tool, patch the file so
  that it has `controls: []`, and Studio deletes it. To remove one control, patch
  it out of the list. Scene values stay as they are.
- Tweaks are not available in web or mobile Studio. Say so there instead of
  writing the file.
