# Tweaks

The **Tweaks** tab keeps quick controls for the values you adjust often: the
light of every torch in a cave, the fog of a level, the cooldown of a slide.
Controls are saved with the project, so they stay after you switch chats, restart
Studio or clone the repository, and they work without an agent.

Tweaks is available in the Ada Studio desktop editor.

## Ask the agent for a control

Open the scene, open **Tweaks** in the right tool strip and press **Ask the
agent**. Agent Chat opens with an unsent request that you can edit, for example:

> Make a tweak for all torch lights in this scene: brightness and colour.

The agent saves a group and the Tweaks icon shows that something new is
available. Ask the same way to add a control to an existing group, or choose
**Change with agent** in the group's menu. Studio checks every control against
the scene before it saves a group.

A tweak can change a component field or an `@export` field of an AdaScript
object. A number that is written as a constant inside script code has to be
exported first; the agent can propose that script change.

## Use the controls

- Drag a slider or type a number. Toggles, colours and lists apply when you
  choose a value.
- A focused slider moves with the arrow keys; **Home** and **End** go to the minimum and maximum.
- A colour takes a `#RRGGBB` value followed by **Return**, which keeps each
  object's transparency; `#RRGGBBAA` sets it too. On macOS and Windows you can
  also press the swatch to open the system colour picker.
- Light settings follow the slider while you drag. Other fields change when you
  release it.
- One drag or typed value is one step in the scene's Undo history. The scene is
  saved the same way as after an Inspector edit.
- Studio shows what a control changes and how many objects that is. Press that
  line to select one of them in the scene; press again for the next one.
- **Mixed** means the objects have different values. Nothing changes until you
  use the control; then they all get the same value.
- With a radiance above 1, a colour control changes the hue and keeps the
  brightness. Black is refused there, because it would erase the brightness.

While Play is running, changes go to the scene and appear after you restart
Play. A group for another scene stays collapsed and offers **Open Scene**. If
that scene file was renamed or deleted, the group offers **Fix with agent**.

## Fix or remove a control

If an object, component or field no longer exists, the control says what is
missing. Choose **Fix with agent**, or **Remove** to take that control out of the
file. The other controls keep working. To remove a whole group, open its menu and
choose **Remove**. Removing changes only the tweak file; scene values stay as
they are. The agent can remove a group too.

## Tweak files

Each group is one file in `Tweaks/`, for example `Tweaks/torches.tweak`. The
file name uses Latin letters, digits, `-` and `_`; the title can be in any
language. Keep these files in version control. They hold labels and bindings;
values are always read from the scene. You can edit them by hand. Studio reads
them again as soon as they change, and when you open the tab. On Linux, changes made outside Studio are
followed only while the `Tweaks` folder that existed when the project opened is still there; otherwise
reopen the tab.

A group looks like this:

```yaml
version: 1
title: Torches
scene: Assets/Scenes/Cave.ascn
controls:
  - id: brightness
    label: Brightness
    kind: number
    min: 0
    max: 8
    step: 0.1
    targets: { name: "Torch*" }
    component: PointLightComponent
    field: intensity
  - id: color
    label: Color
    kind: color
    targets: { name: "Torch*" }
    component: PointLightComponent
    field: radiance
  - id: shadows
    label: Shadows
    kind: toggle
    targets: { all: true }
    component: PointLightComponent
    field: castShadows
```

| Key | Meaning |
| --- | --- |
| `kind` | `number`, `toggle`, `color` or `choice` |
| `min`, `max`, `step`, `unit` | Range of a number; `min` and `max` are required |
| `options` | Values of a choice, each with `value` and `label` |
| `targets` | Exactly one of `ids`, `name` (with `*` and `?`, case-sensitive) or `all: true` |
| `component` or `script` | The component type, or the AdaScript object |
| `field` | The field to change |

`targets` only includes objects that have that component or script. A `name`
match follows objects you add later; an `ids` list does not grow. Objects inside
nested scene instances are not targets.

A colour control works with colour fields and with the `radiance` of point and
spot lights. Directional lights do not have a colour control.

A project can have 64 groups, each with up to 32 controls, and a control can
change up to 1,000 objects. A file that cannot be read is listed with the reason
and is left unchanged.
