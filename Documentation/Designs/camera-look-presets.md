# Camera Look Presets

Status — Proposed design for approval.

Date — 2026-11-30.

## Goal

Give a 3D camera a cinematic default look in one step, similar to what a new
camera shows in mainstream engines such as Unreal Engine 5: eye adaptation,
soft bloom, a light vignette and a filmic tone curve. The current neutral look
(everything off except ACES) stays the engine default, so existing scenes and
golden frames do not change.

Classification: improvement of the existing Environment 3D post-processing
(ADR-0019). No new rendering pass or shader is required.

## Scope

| In scope | Out of scope |
| --- | --- |
| A named preset type and a `Filmic` preset of `PostProcess3D` values in the engine. | Changing `PostProcess3D()` or `Environment3D()` defaults. |
| A **Look Preset** dropdown at the top of the Environment 3D inspector. | New effects (lens flares, a parametric Unreal filmic curve, SSAO). |
| New **Camera 3D** entities created in Studio get Environment 3D with the Filmic look. | Motion blur in the preset: it has no Studio inspector field yet, and a hidden effect would surprise authors. |
| A user-facing DocC article. | Camera field of view (see Alternatives). |

## Engine API

`Sources/AdaCorePipelines/CorePipelines/PostProcess3D.swift` gains:

```swift
public enum PostProcessPreset3D: String, Codable, Sendable, CaseIterable {
    /// Today's defaults: ACES only, every other effect off.
    case neutral
    /// Eye adaptation, soft bloom, light vignette and ACES.
    case filmic

    public var settings: PostProcess3D { ... }
    /// The preset whose values `settings` equals in every preset-owned field, or nil.
    public static func matching(_ settings: PostProcess3D) -> PostProcessPreset3D?
}
```

A preset is applied by copying its values. Scenes store only the resulting
values, never the preset name, so the `.ascn` format, decoding and runtime are
unchanged. A scene authored with the preset renders identically in a build that
predates this change.

### Filmic values

Preset-owned fields are tone mapper, exposure, auto exposure, bloom and
vignette. Fields the preset does not own (color grading, LUT, depth of field,
lens, motion blur) are left exactly as they are when the preset is applied.

| Field | Neutral | Filmic (starting value) | Unreal 5 reference |
| --- | --- | --- | --- |
| Tone mapper | ACES | ACES | Filmic (ACES-fitted) |
| Exposure compensation | 0 EV | 0 EV | 1.0 EV with extended range |
| Auto exposure | off | on, −3…+3 EV | on, histogram |
| Speed when scene darkens (`speedUp`) | 1 | 1 | Speed Down 1 |
| Speed when scene brightens (`speedDown`) | 2.5 | 3 | Speed Up 3 |
| Bloom | off | on, intensity 0.3, threshold 0.8, knee 0.5, scatter 0.7 | on, 0.675, no threshold |
| Vignette | 0 | 0.4, radius 0.75, smoothness 0.4 | 0.4 |

Unreal's "Speed Up" means dark-to-bright adaptation, which lowers gain; that is
AdaEngine's `speedDown`. The bloom and vignette scales differ between engines,
so the starting values are tuned once during implementation against a reference
scene and the final numbers recorded in this document and the article.

## Studio behavior

1. The Environment 3D inspector shows **Look Preset** as its first row, using
   the shared `DropDown` control. Options: **Neutral**, **Filmic**. When the
   current values match no preset, the control shows **Custom** (not selectable).
2. Choosing a preset writes all preset-owned fields in one scene history entry.
   Undo restores the previous values. Selecting the already-shown preset does
   nothing and adds no history entry.
3. Editing any preset-owned field afterwards changes the shown value to
   **Custom**; the edit itself is unaffected.
4. **Add Entity → Camera 3D** adds Camera, Visibility and Environment 3D. The
   Environment 3D payload equals today's default payload except for the Filmic
   post-process values. Camera 2D and the generic **Camera** preset are
   unchanged.
5. A muted caption under the **Look Preset** label explains: "Applies a set of
   exposure, bloom and vignette values. You can edit them afterwards." It
   replaces the hover tooltip in the mockup: AdaUI has no general tooltip
   modifier, and a caption also works on touch (the existing LUT field uses the
   same pattern). The user approved this change on 2026-12-01. Labels are
   localized in English and Russian.

## Alternatives considered

- **Change engine defaults.** Rejected by the user: changes every existing
  scene and all golden frames.
- **Store the preset name and resolve at runtime.** Rejected: hidden coupling,
  scene format change and surprising updates if preset values are re-tuned.
- **Include screen-space reflections in Filmic.** Rejected for now: SSR is a
  scene-dependent cost and lives outside `PostProcess3D`.
- **Match Unreal's 90° horizontal field of view.** AdaEngine's
  `PerspectiveProjection.fieldOfView` is vertical (default 70°, about 102°
  horizontal at 16:9). Unreal's 90° horizontal is about 59° vertical. Camera
  framing is game-specific and not a post-process concern, so it is excluded.

## Constraints and platform impact

- No shader, render graph or GPU change. Bloom and auto exposure already exist
  on SAGA Metal, Vulkan and WebGPU; enabling them costs what those passes
  already cost (one bloom chain and one exposure meter per camera).
- The DOM/web Studio inspector uses the same descriptor fields; the dropdown
  is added wherever Environment 3D is edited. iOS Studio uses a touch-sized
  row (44 pt).

## Acceptance criteria

- `PostProcessPreset3D.neutral.settings == PostProcess3D()`.
- `matching` returns the preset after applying it, and nil after any
  preset-owned field is changed; non-owned fields never affect matching.
- Applying a preset preserves color grading, LUT, depth of field, lens and
  motion blur values.
- Applying a preset in Studio is one undo step; undo restores prior values.
- A new Camera 3D entity's Environment 3D matches Filmic; all other Environment
  3D fields equal `Environment3D()` defaults.
- Existing golden frames pass unchanged. One new golden frame records a scene
  rendered with Filmic.
- Rendered Studio checks: dropdown closed, open, hover, keyboard focus,
  **Custom** state, English and Russian, narrow inspector width.

## User documentation

- New article `Sources/AdaEngine/AdaEngine.docc/Articles/3D/CameraLook.md`:
  what the presets do, the value table, how to apply one in Studio and in code,
  what stays untouched, cost and limitations.
- Navigation: add `<doc:CameraLook>` beside `<doc:Atmosphere>` in
  `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. The offline Studio catalog
  includes it through `Editor/scripts/update-offline-documentation.py`.
- Code example in the article is compiled by a test.
- Checks: DocC build and `update-offline-documentation.py --check`.

## Visual proposal

See `Documentation/Designs/assets/camera-look-presets.png`.
