# Data model

## Group (one file `Tweaks/<name>.tweak`)

| Field | Rule |
| --- | --- |
| `version` | required, `1` |
| `title` | 1 to 80 characters |
| `scene` | project-relative `.ascn`, `.scene` or `.scn` path without `..` |
| `controls` | 1 to 32 |

`<name>` matches `[A-Za-z0-9_-]{1,64}`. Unknown keys are errors.

## Control

| Field | Rule |
| --- | --- |
| `id` | 1 to 64, unique in the group |
| `label` | 1 to 80 characters |
| `kind` | `number`, `toggle`, `color`, `choice` |
| `min`, `max` | required for `number`; finite, `min < max` |
| `step` | optional, finite and positive |
| `unit` | optional, up to 12 characters, `number` only |
| `options` | required for `choice`: 1 to 64 distinct values with labels |
| `targets` | exactly one of `ids` (1 to 1,000), `name`, `all: true` |
| `component` or `script` | exactly one identifier |
| `field` | a field of that component or script |

## Resolved control state

- `ready(value)`: every target has the same value.
- `mixed`: targets differ.
- `broken(reason)`: no targets, unknown component, script or field, or an incompatible field kind.

Group states: ready, other scene, unreadable file.

Kind compatibility: `number` with float and int fields; `toggle` with bool; `color` with colour fields and local-light `radiance`; `choice` with enumeration, string and int fields.
