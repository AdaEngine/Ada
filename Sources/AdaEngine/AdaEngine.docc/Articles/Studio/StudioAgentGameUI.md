# Game interfaces built by the Studio agent

The agents that build games in Ada Studio (the workflows described in the
[agent catalog](doc:StudioAgentCatalog)) follow three bundled skills when they make a
heads-up display, a menu or any in-game button. The goal is an interface that
belongs to the game: it shows what this genre's players expect, looks made of
the same material as the world, stays out of the way, and answers when touched.

## What the agent does

For a new game the agent works in this order:

1. **HUD table.** Before building, the design document lists every HUD element
   with the reason it exists (the genre, your brief or a mechanic), when it is
   visible, which game value drives it, how it reacts and its status. Genre
   basics are added without being asked: a health bar and a reticle in a
   shooter, a day and money display in a farming game, a dialogue box in a
   narrative game. An element whose mechanic the game does not have is left
   out.
2. **Interface art direction.** Five lines derived from the game's own art
   direction: material, shapes and edges, color roles, icon style and one
   signature detail. There is no default skin.
3. **Textures and sounds with the art.** Panels, buttons and icons are made for
   the game (or supplied by you) together with the gameplay art. Resizable
   frames keep their corners undistorted.
4. **Building from recipes.** Resource bars, icon counters, textured panels and
   buttons, button sounds, marker minimaps and damage flashes come from tested
   recipes whose placeholder look the agent replaces.
5. **Review.** The agent captures a gameplay frame and checks it against a list
   (see below). Where the host offers a reviewer with a fresh context, the
   reviewer gets the frame; otherwise the agent reports a self-check.

For a game that already exists the agent names the genre elements it finds
missing and what each would show, then adds them only after you agree. An
element you remove stays removed.

## What the screen looks like

- At most five HUD groups are visible at once during play, unless the design
  document says why the genre needs more.
- Information that matters only sometimes appears only then.
- There are no control hints or instructions on the gameplay screen, and no
  game title. A list of controls may live in the pause menu.
- A panel without information is not drawn, and icons are drawn, not emoji.
- Buttons have normal, hover, pressed, focused and disabled looks and a short
  sound for pointer entry and for activation. Nothing essential depends on
  hover, so touch devices work with press feedback alone.
- Damage, healing, a reward and a resource running low change the related
  element visibly; damage and reward are also heard.

## A worked example: a resource bar

The bar's fill width is computed in a script from a health component, clamped to
the track, and bound into a `.ui` scene. The agent's recipe has this shape:

```text
@component(id: "game.vitals")
struct Vitals {
    @export var health = 100.0;
    @export var maxHealth = 100.0;
}

@scriptable(id: "game.health-bar")
class HealthBar {
    @component(required: true) var vitals: Vitals;
    @export var fillWidth = 200.0;

    func update(context) {
        fillWidth = 200.0 * Math.clamp(vitals.health / vitals.maxHealth, 0.0, 1.0);
    }
}
```

The `.ui` file declares a number input `fillWidth` and gives the fill node a
`frame` whose `width` is `{"binding": "fillWidth"}`. The scene's UI component
maps the input to the script field with `scriptBindings`. The recipe's colors
are a deliberate placeholder (flat magenta and gray); the agent replaces them
with the game's own look. The same recipes are compiled and run by the Studio
test suite, so a recipe in the skill is a recipe that works.

## Limits

The agent tells you when the game needs something the current UI features
cannot do, and does not present a placeholder as finished:

- font choice (only the size can be set), so special lettering is an image;
- transitions and animation modifiers (motion comes from values a script
  changes every frame);
- a minimap that renders terrain (markers show positions only);
- sounds inside button styles (sounds go through a cue and an audio system);
- different images for hover and keyboard focus (they share one image);
- hover on touch devices.

Game interfaces made with AdaUI overlays are part of the captured frame in scene Play
and in the Run window. If a frame still lacks the interface (an AdaScript view entry, or an older
Studio build), the agent keeps the AdaUI interface, marks the visual checks as manual and tells you
how to look at the running game.

## See also

- [Genre skills for game-building agents](doc:StudioAgentGenreSkills)
- [Agent catalog](doc:StudioAgentCatalog)
