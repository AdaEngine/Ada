---
name: ada-game-ui-recipes
description: "Tested HUD building blocks: resource bar, icon counter, textured button, button sounds, minimap, damage flash. Load when building the HUD."
---

# Game UI Recipes

Each recipe is a small working fragment: a `.ui` scene under `Assets/UI/`, the AdaScript that drives it, and the scene wiring. They teach structure and bindings. **Their look is a placeholder** (flat magenta and gray): replace colors, shapes and images with this game's interface art direction from `ada-game-ui`. Never ship the placeholder look.

## How a HUD gets its values

1. Gameplay keeps its state in `@component` structs.
2. A `@scriptable` class on the HUD entity binds that component (`@component(required: true) var state: Type;`) and copies what the HUD shows into `@export` fields in `update(context)`.
3. The entity's `UIComponent` points at the `.ui` file. Its `scriptBindings` map each `.ui` input name to `{"script": <scriptable id>, "field": <exported field>}`, and `scriptActions` map each `.ui` action name to `{"script": <id>, "method": <@uiAction method>}`.
4. A `.ui` argument or modifier argument written as `{"binding": "<input>"}` follows the input: frame sizes, positions, opacity, text and `If` conditions.

The scriptable and the `UIComponent` must be on the same entity. Run the game to check the result. If the HUD is missing from a captured frame, see the capture note in `ada-game-ui`.

Placing HUD groups on the screen: make the root a full-size `FreeLayout` and give each group, as a direct child, `relativePosition` (`x` and `y` from 0 to 1; 0 is the left or top edge, 1 the right or bottom edge, and the group's own size is accounted for, so `x: 1` is flush right). Use about 0.02 and 0.98 for a margin. Do not place groups with a full-size `ZStack` plus `flexibleFrame` `alignment`: it does not move a group to a corner, so every group lands in the middle and they overlap. Three groups in three corners:

```json Corners.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "inputs": [],
  "root": {
    "id": "hud-root",
    "type": "FreeLayout",
    "modifiers": [{"type": "flexibleFrame", "arguments": {"maxWidth": {"value": 100000}, "maxHeight": {"value": 100000}}}],
    "children": [
      {"id": "top-left-group", "type": "Text", "arguments": {"text": {"value": "Health"}}, "modifiers": [{"type": "relativePosition", "arguments": {"x": {"value": 0.02}, "y": {"value": 0.03}}}]},
      {"id": "top-right-group", "type": "Text", "arguments": {"text": {"value": "Gold"}}, "modifiers": [{"type": "relativePosition", "arguments": {"x": {"value": 0.98}, "y": {"value": 0.03}}}]},
      {"id": "bottom-left-group", "type": "Text", "arguments": {"text": {"value": "Quest"}}, "modifiers": [{"type": "relativePosition", "arguments": {"x": {"value": 0.02}, "y": {"value": 0.97}}}]}
    ]
  }
}
```

## Resource bar

A bar whose fill width follows a value. The fill width is computed in script, clamped to the track, so an out-of-range value cannot break layout. For a textured bar, replace both `Rectangle` nodes with `Image` nodes (`resizable` with cap insets for the track, a plain image for the fill).

```ada ResourceBar.ada
@component(id: "recipe.vitals")
struct Vitals {
    @export var health = 100.0;
    @export var maxHealth = 100.0;
}

@scriptable(id: "recipe.health-bar")
class HealthBar {
    @component(required: true) var vitals: Vitals;
    // The track width (200) must match the `width` of the track frame in ResourceBar.ui; keep both in sync.
    @export var fillWidth = 200.0;

    func update(context) {
        fillWidth = 200.0 * Math.clamp(vitals.health / vitals.maxHealth, 0.0, 1.0);
    }
}
```

```json ResourceBar.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "inputs": [{"name": "fillWidth", "type": "number", "defaultValue": 200}],
  "root": {
    "id": "hud-root",
    "type": "FreeLayout",
    "modifiers": [
      {"type": "flexibleFrame", "arguments": {"maxWidth": {"value": 100000}, "maxHeight": {"value": 100000}}}
    ],
    "children": [
      {
        "id": "health-bar",
        "type": "ZStack",
        "arguments": {"alignment": {"value": "leading"}},
        "modifiers": [
          {"type": "relativePosition", "arguments": {"x": {"value": 0.02}, "y": {"value": 0.03}}}
        ],
        "children": [
          {
            "id": "health-track",
            "type": "Rectangle",
            "arguments": {"color": {"value": "#444444ff"}},
            "modifiers": [{"type": "frame", "arguments": {"width": {"value": 200}, "height": {"value": 16}}}]
          },
          {
            "id": "health-fill",
            "type": "Rectangle",
            "arguments": {"color": {"value": "#ff00ffff"}},
            "modifiers": [{"type": "frame", "arguments": {"width": {"binding": "fillWidth"}, "height": {"value": 16}}}]
          }
        ]
      }
    ]
  }
}
```

```json ResourceBar.bindings.json
{"scriptBindings": {"fillWidth": {"script": "recipe.health-bar", "field": "fillWidth"}}}
```

## Icon counter

An icon with a number: coins, ammunition, keys. The count is text, so the script turns the number into a string. Give the text a fixed width and `lineLimit` so a long number cannot push other elements around. The icon is drawn for this game; the sprite script is a placeholder.

```ada IconCounter.ada
@component(id: "recipe.wallet")
struct Wallet {
    @export var coins = 0;
}

@scriptable(id: "recipe.coin-counter")
class CoinCounter {
    @component(required: true) var wallet: Wallet;
    @export var amount = "0";

    func update(context) {
        amount = "" + wallet.coins;
    }
}
```

```json IconCounter.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "inputs": [{"name": "amount", "type": "string", "defaultValue": "0"}],
  "root": {
    "id": "coin-counter",
    "type": "HStack",
    "arguments": {"spacing": {"value": 6}},
    "children": [
      {
        "id": "coin-icon",
        "type": "Image",
        "arguments": {"path": {"value": "@res://UI/coin.png"}},
        "modifiers": [{"type": "frame", "arguments": {"width": {"value": 24}, "height": {"value": 24}}}]
      },
      {
        "id": "coin-amount",
        "type": "Text",
        "arguments": {"text": {"binding": "amount"}},
        "modifiers": [
          {"type": "fontSize", "arguments": {"value": {"value": 20}}},
          {"type": "lineLimit", "arguments": {"value": {"value": 1}}},
          {"type": "frame", "arguments": {"width": {"value": 72}, "height": {"value": 24}, "alignment": {"value": "leading"}}}
        ]
      }
    ]
  }
}
```

```json IconCounter.bindings.json
{"scriptBindings": {"amount": {"script": "recipe.coin-counter", "field": "amount"}}}
```

Placeholder icon, 16 by 16 pixels, generated with `editor.sprite.generate` to `Assets/UI/coin.png`:

```ada coin.sprite.ada
func build(sprite) {
    sprite.size(16, 16);
    sprite.palette(1, 40, 24, 8);
    sprite.palette(2, 240, 190, 40);
    sprite.palette(3, 255, 240, 160);
    sprite.circle(8, 8, 7, 1);
    sprite.circle(8, 8, 6, 2);
    sprite.rect(6, 4, 7, 11, 3);
}
```

## Textured panel and button

A panel and a button that use images made for the game. The panel and the four button states are separate images with a border that stays undistorted when the node is resized: the `Image` node (`resizable`) and `textureButtonStyle` both take cap insets in pixels. The placeholder sprites below draw a plain frame; draw the real material (leather, metal, paper, glass) from the interface art direction. The button style shows the `highlighted` image for both pointer hover and keyboard focus.

Generate `Assets/UI/panel.png` once, and `button-normal.png`, `button-hover.png`, `button-pressed.png` and `button-disabled.png` from the button script by changing only the line `var state = 0;` to `1`, `2` and `3`. Sprite generation never overwrites, so use new names for revisions.

```ada panel.sprite.ada
func build(sprite) {
    sprite.size(24, 24);
    sprite.palette(1, 20, 20, 30);
    sprite.palette(2, 70, 70, 90);
    sprite.palette(3, 40, 40, 56);
    sprite.fill(1);
    sprite.rect(1, 1, 22, 22, 2);
    sprite.rect(3, 3, 20, 20, 3);
}
```

```ada button.sprite.ada
func build(sprite) {
    var state = 0;        // 0 normal, 1 hover, 2 pressed, 3 disabled
    sprite.size(24, 24);
    sprite.palette(1, 20, 20, 30);
    sprite.palette(2, 90, 90, 120);
    sprite.palette(3, 120, 120, 160);
    sprite.palette(4, 60, 60, 80);
    sprite.palette(5, 50, 50, 55);
    sprite.fill(1);
    var face = 2;
    if (state == 1) { face = 3; }
    if (state == 2) { face = 4; }
    if (state == 3) { face = 5; }
    sprite.rect(2, 2, 21, 21, face);
}
```

```json TexturedMenu.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "actions": [{"name": "resume"}],
  "root": {
    "id": "menu-panel",
    "type": "VStack",
    "arguments": {"spacing": {"value": 12}},
    "modifiers": [
      {"type": "padding", "arguments": {"value": {"value": 24}}},
      {
        "type": "background",
        "children": [
          {
            "id": "menu-panel-art",
            "type": "Image",
            "arguments": {
              "path": {"value": "@res://UI/panel.png"},
              "capTop": {"value": 8}, "capLeading": {"value": 8}, "capBottom": {"value": 8}, "capTrailing": {"value": 8}
            }
          }
        ]
      },
      {"type": "frame", "arguments": {"width": {"value": 240}, "height": {"value": 160}}}
    ],
    "children": [
      {
        "id": "menu-title",
        "type": "Text",
        "arguments": {"text": {"value": "Paused"}},
        "modifiers": [{"type": "fontSize", "arguments": {"value": {"value": 22}}}]
      },
      {
        "id": "resume-button",
        "type": "Button",
        "arguments": {"title": {"value": "Resume"}},
        "actions": {"action": "resume"},
        "modifiers": [
          {
            "type": "textureButtonStyle",
            "arguments": {
              "normal": {"value": "@res://UI/button-normal.png"},
              "highlighted": {"value": "@res://UI/button-hover.png"},
              "pressed": {"value": "@res://UI/button-pressed.png"},
              "disabled": {"value": "@res://UI/button-disabled.png"},
              "capTop": {"value": 8}, "capLeading": {"value": 8}, "capBottom": {"value": 8}, "capTrailing": {"value": 8}
            }
          },
          {"type": "frame", "arguments": {"width": {"value": 160}, "height": {"value": 40}}}
        ]
      }
    ]
  }
}
```

```json TexturedMenu.bindings.json
{"scriptBindings": {}, "scriptActions": {"resume": {"script": "recipe.menu", "method": "resume"}}}
```

```ada TexturedMenu.ada
@scriptable(id: "recipe.menu")
class Menu {
    @export var resumed = false;

    @uiAction
    func resume() {
        resumed = true;
    }
}
```

Replace `resumed` with your own resume logic: set a field that a gameplay system reads, and unpause there.

## Button sounds

Pointer entry and activation each play their own short sound. A `.ui` button exposes `pointerEnter`, `pointerLeave`, `focusGained`, `focusLost` and `action`. The handler cannot play audio directly, so it raises a cue in a shared `@resource`, and one system starts the `AudioSource` entity whose `UiSound` component names that cue. Use one `AudioSource` entity per sound so the two never restart each other. Generate the sounds with `ada-sound-design`; the scripts below are placeholders to replace with sounds that fit the game. Keep pointer-entry sounds quieter than activation sounds. Touch has no pointer entry: the activation sound alone must feel complete, and nothing may depend on hover.

```ada ButtonSounds.ada
@resource(id: "recipe.ui-cues")
struct UiCues {
    @export var hover = false;
    @export var press = false;
}

@component(id: "recipe.ui-sound")
struct UiSound {
    @export var cue = "press";
}

@scriptable(id: "recipe.menu-buttons")
class MenuButtons {
    @res var cues: UiCues;

    @uiAction
    func hovered() { cues.hover = true; }

    @uiAction
    func pressed() { cues.press = true; }
}

@system(scheduler: "update", id: "recipe.ui-sound-player")
class UiSoundPlayer {
    @res var cues: UiCues;
    @query(AudioSource, UiSound) var sounds;

    func update(context) {
        for (var row in sounds) {
            if (row.uiSound.cue == "hover" && cues.hover) { row.audioSource.play = true; }
            if (row.uiSound.cue == "press" && cues.press) { row.audioSource.play = true; }
        }
        cues.hover = false;
        cues.press = false;
    }
}
```

```json ButtonSounds.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "actions": [{"name": "hovered"}, {"name": "pressed"}],
  "root": {
    "id": "menu-button",
    "type": "Button",
    "arguments": {"title": {"value": "Play"}},
    "actions": {"action": "pressed", "pointerEnter": "hovered"},
    "modifiers": [
      {"type": "frame", "arguments": {"width": {"value": 160}, "height": {"value": 40}}}
    ]
  }
}
```

```json ButtonSounds.bindings.json
{"scriptBindings": {}, "scriptActions": {"pressed": {"script": "recipe.menu-buttons", "method": "pressed"}, "hovered": {"script": "recipe.menu-buttons", "method": "hovered"}}}
```

In the scene, add two entities, each with an `AudioSource` (`source` set to the generated WAV) and a `UiSound` component (`cue` set to `hover` or `press`), as in `ada-sound-design`. Put both entities on the camera entity or a child of it: sound volume falls with the distance to the listener, so an interface sound left at the world origin is quiet or silent once the camera moves.

```ada hover.sound.ada
func build(sound) {
    var v = sound.tone("square", 880, 0.05);
    sound.envelope(v, 0.002, 0.04, 0.0);
    sound.peak(0.35);
}
```

```ada press.sound.ada
func build(sound) {
    var v = sound.tone("square", 440, 0.12);
    sound.sweep(v, 660);
    sound.envelope(v, 0.002, 0.1, 0.0);
    sound.peak(0.7);
}
```

## Marker minimap

A square map with one marker for a target. The map is a `FreeLayout`: `relativePosition` works only on its direct children, and it places a child's edges (0 is the left or top edge, 1 the right or bottom edge), so the marker never leaves the map. The script converts a world offset into a position from 0 to 1 (`range` is how far the map sees from the player) and clamps it, because `relativePosition` rejects values outside 0...1. The map does not draw terrain. For several markers use a fixed set of marker fields (`firstX`, `firstY`, `secondX`, ...) and `If` nodes to hide unused ones; flip the sign of the Y term when your world's Y axis points up.

```ada Minimap.ada
@component(id: "recipe.radar")
struct Radar {
    @export var playerX = 0.0;
    @export var playerY = 0.0;
    @export var targetX = 0.0;
    @export var targetY = 0.0;
    @export var range = 50.0;
}

@scriptable(id: "recipe.minimap")
class Minimap {
    @component(required: true) var radar: Radar;
    @export var markerX = 0.5;
    @export var markerY = 0.5;

    func update(context) {
        markerX = Math.clamp(0.5 + (radar.targetX - radar.playerX) / (radar.range * 2.0), 0.0, 1.0);
        markerY = Math.clamp(0.5 + (radar.targetY - radar.playerY) / (radar.range * 2.0), 0.0, 1.0);
    }
}
```

```json Minimap.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "inputs": [
    {"name": "markerX", "type": "number", "defaultValue": 0.5},
    {"name": "markerY", "type": "number", "defaultValue": 0.5}
  ],
  "root": {
    "id": "minimap",
    "type": "FreeLayout",
    "children": [
      {
        "id": "target-marker",
        "type": "Circle",
        "arguments": {"color": {"value": "#ff00ffff"}},
        "modifiers": [
          {"type": "frame", "arguments": {"width": {"value": 8}, "height": {"value": 8}}},
          {"type": "relativePosition", "arguments": {"x": {"binding": "markerX"}, "y": {"binding": "markerY"}}}
        ]
      }
    ],
    "modifiers": [
      {"type": "frame", "arguments": {"width": {"value": 120}, "height": {"value": 120}}},
      {"type": "background", "arguments": {"color": {"value": "#222222cc"}}}
    ]
  }
}
```

```json Minimap.bindings.json
{"scriptBindings": {"markerX": {"script": "recipe.minimap", "field": "markerX"}, "markerY": {"script": "recipe.minimap", "field": "markerY"}}}
```

## Damage flash

A full-screen tint that appears when health drops and disappears after a short time. The scriptable remembers the last health value and counts a timer down with `context.deltaTime`. `allowsHitTesting` false keeps the tint from blocking buttons. Pair it with a sound and, for the bar, a visible change (see `ada-game-ui`). Keep it brief and low in opacity; never flash the whole screen repeatedly.

```ada DamageFlash.ada
@component(id: "recipe.health")
struct Health {
    @export var current = 100.0;
}

@scriptable(id: "recipe.damage-flash")
class DamageFlash {
    @component(required: true) var health: Health;
    @export var flashing = false;
    var lastHealth = -1.0;
    var timeLeft = 0.0;

    func update(context) {
        if (lastHealth >= 0.0 && health.current < lastHealth) {
            timeLeft = 0.25;
        }
        lastHealth = health.current;
        timeLeft = timeLeft - context.deltaTime;
        flashing = timeLeft > 0.0;
    }
}
```

```json DamageFlash.ui
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "inputs": [{"name": "flashing", "type": "bool", "defaultValue": false}],
  "root": {
    "id": "flash-layer",
    "type": "If",
    "arguments": {"condition": {"binding": "flashing"}},
    "children": [
      {
        "id": "damage-flash",
        "type": "Rectangle",
        "arguments": {"color": {"value": "#ff000060"}},
        "modifiers": [
          {"type": "allowsHitTesting", "arguments": {"value": {"value": false}}}
        ]
      }
    ]
  }
}
```

```json DamageFlash.bindings.json
{"scriptBindings": {"flashing": {"script": "recipe.damage-flash", "field": "flashing"}}}
```

## What the current UI features cannot do

Tell the user when the game needs one of these, and do not present a placeholder as the finished element:

- **Font choice**: the `.ui` catalog has `fontSize` but no font family. Lettering in a special style has to be an image.
- **Transitions and animation modifiers**: there are none. Motion comes from script-driven values (size, offset, opacity, position) changing each frame.
- **A minimap that renders terrain or the world**: a marker map shows positions only.
- **Sounds inside button styles**: sounds go through the cue and system pattern above.
- **Progress bar, radial cooldown and gradient fills**: build bars from frames and images; a cooldown is a growing or shrinking frame, not a sweeping arc.
- **Different hover and keyboard-focus images**: the texture button style shows one image for both.
- **Hover on touch**: there is none; do not make anything essential depend on it.
