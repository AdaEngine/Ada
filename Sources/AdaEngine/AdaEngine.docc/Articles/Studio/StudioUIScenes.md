# UI scenes

Create a **UI Scene** from the project browser's **New** menu. `.ui` files contain
versioned YAML and open in a dedicated designer. They are reusable AdaUI resources,
not entity scenes.

The palette inserts into the selected container. Compose with HStack, VStack,
ZStack, Grid and lazy stacks; use ScrollView around overflowing content. Drag
components from the palette, existing hierarchy rows, or elements on the canvas.
The highlighted container accepts the drop; VStack/HStack show an insertion line.
Hierarchy rows accept nesting in the middle and sibling insertion at their edges.
Empty canvas space creates a `FreeLayout` around the existing root, preserving its
layout. Free children use the `relativePosition` modifier: X/Y run from 0 to 1 over
the space remaining after measuring the child, so resizing needs no manual anchors.
Moving back into a stack removes free positioning. Each drop is one Undo step;
Escape, cancelled touches and dropping outside the designer cancel the operation.
On iPad, hold for 300 ms to drag; a quick swipe scrolls. Compact layouts reveal the
canvas while retaining the active drag. New FreeLayout assets require a runtime
that includes these descriptors; existing assets keep their layout.
The inspector edits properties, bindings, actions and ordered modifiers. Select
**Add content from palette** on a background/overlay modifier to fill its content
slot. **Design** selects and arranges nodes; **Interact** runs the controls against preview data.
**YAML** exposes the source, including diagnostics for unresolved exports.

The root inspector declares inputs with types and preview defaults, and named
actions. Property **Value / Binding** switches between a literal and a data path.
If reads a boolean binding; ForEach reads an array and a stable `idKey`, exposing
its current object as `item`. View state survives reordering by ID. A UI node
includes another `.ui`, with explicit input and action mappings. Open that source
with **Open UI source**. Include cycles are errors.

## Place UI in a 3D scene

In native Studio, select an entity, add **UI Component** and change **Render Mode** to **World Space**. Choose a .ui document, a native AdaScript View or a registered Swift View. For a script, enter a project path such as `Sources/UI/Hero.ada` and the View identifier. The same script field and action mappings used by overlays work here.

Start with a width of 0.2 m, height of 0.1 m and 1,000 points per metre. This gives the content 200 by 100 layout points. All three numbers must be positive and finite. The texture is limited to 2,048 pixels per side. Use the Transform gizmo to move the centre, rotate the panel or scale the entire assembly. Local +Y points up, +Z goes forward and the front faces −Z. Parenting a panel to a character makes it follow that character.

- **Billboard** set to **Face Camera** rotates the panel toward the active camera while preserving the saved Transform.
- **Depth Test** lets opaque geometry cover the panel. Turn it off for a marker that must stay visible. A camera target needs matching depth and output dimensions for depth testing.
- **Interactive** lets a control capture a press. Turn it off for a label. In Edit, click a panel to select its entity. In Play, press and release over a button to run its action. Moving away before release cancels the press.

Save the scene and reopen it in 3D. Check the source path, identifier and project bindings in the console if content is missing. A script that returns a SpatialView can declare several panels relative to the entity. Each attachment then supplies its own size. No additional panel surrounds the group.

## Runtime

```swift
let data = UIBindingContext(values: ["playerName": .string("Ada")])
data.on("startGame") { arguments in /* start the game */ }
let component = try UIComponent(
    ui: "HUD.ui", context: data, behaviour: .overlay,
    resourceRoot: assetsDirectory
)
```

`data.bind("playerName", to: ...)` connects a `Binding<UIValue>` to existing game
state. Contexts are main-actor isolated. Factories receive detached values,
bindings and scoped actions; they must not access a VM or mutate the ECS world
while constructing a View. Custom control event callbacks use `inputs.perform`.

## Bind a designed Text to a gameplay script

1. In the UI Editor, declare a string input `title` under **Inputs & actions**,
   with a preview default such as `Hello`.
2. Select the Text, switch its `text` property to **Binding**, and select/type `title`.
3. In the entity scene, attach the gameplay script and a **UI Component** to the
   same entity. Choose **.ui document** in **Source type** and select the resource
   from **UI file**. The inspector shows the selected path and render mode.
4. Under **Script field bindings**, find the `title` row and open its field selector.
   Search for and select the attached script’s exported field. **Match by name**
   fills empty rows with an unambiguous match. Leave **Data context** empty under
   **Advanced**. Use **Not bound** in the field selector to clear a mapping.
5. Save the entity scene and press Play. The UI Editor uses preview defaults;
   gameplay fields are evaluated in Play mode.

For example, attach this AdaScript:

```adascript
@scriptable(id: "game.hud")
class HUD {
    @export var title = "Hello";

    func ready(context) {
        title = "Game started";
    }

    // Assign title from update, event, or other gameplay code as needed.
}
```

The mapping is stored in the `.ascn` UI component, so it survives reopening the
project. Only exported fields of scripts on the same entity are eligible. UI
input and field types must agree: for a Text's `text`, export a string (format
numeric scores in game code). Object inputs also support paths such as `player.name`.

The equivalent runtime setup is:

```swift
let ui = UIComponent(source: .init(
    path: "@res://HUD.ui",
    scriptBindings: ["title": .init(script: "game.hud", field: "title")]
))
// Attach ui and the registered game.hud script to the same entity.
// DefaultPlugins includes ScriptableObjectPlugin; custom hosts must add it.
```

After script updates, `ScriptUIBindingSystem` publishes detached values into the
component's context. AdaUI refreshes when those values change. TextField/TextEditor
edits queue a write back to the exported field on the next synchronization pass;
view construction never calls the script VM. Replacing the script discards pending
edits for the old instance. Missing scripts, unavailable fields and rejected writes
are recorded in `ui.scriptBindingContext?.diagnostics`. The inspector also flags
missing inputs/fields and incompatible scalar types.

Swift game models can continue using `UIBindingContext.bind` directly. Native
`ScriptableObject` subclasses using the same entity mapping implement
`readExportedField(_:)` and `writeExportedField(_:value:)`, and register their field
metadata. AdaScript supplies these accessors automatically for `@export` fields.

See [BoundLabel.ui](https://github.com/AdaEngine/Ada/blob/main/Documentation/Examples/UIScenes/Assets/BoundLabel.ui)
and [HUD.ada](https://github.com/AdaEngine/Ada/blob/main/Documentation/Examples/UIScenes/Scripts/HUD.ada) for a minimal pair.

## Bind a Button to an AdaScript method

1. In the `.ui` root inspector, add an action named `addCoin` under **Inputs & actions**.
2. Select the Button and assign `addCoin` to its **Action** slot.
3. Attach this script and the UI Component to the same entity in the entity scene.

```adascript
@scriptable(id: "game.coin-hud")
class CoinHUD {
    @export var coins = 0;

    @uiAction
    func addCoin() {
        coins += 1;
    }
}
```

4. Expand **Script actions** on the UI Component and add a binding for `addCoin`,
   choose `game.coin-hud`, and select `addCoin` as the handler. Save the scene and press Play.

Button activations are delivered in order after the scene applies any pending script field edits.
The inspector indicates when the scene action or the script handler is missing.

### Pointer, focus, and text edits

Button and TextField expose `pointerEnter`, `pointerLeave`, `focusGained`, and
`focusLost`. Map an event slot to a named UI action and bind its handler in the
same way as Button activation.

For a TextField, add a named action under **Inputs & actions**, then assign it to
`textInserted` or `textDeleted`. The designer fills in the event's parameters when
the named action has none. In YAML, use string parameters named `text` and `inserted`
for insertion or `text` and `deleted` for deletion. A handler with one untyped
parameter receives an object with those fields.

```adascript
    @uiAction
    func searchUpdated(edit) {
        query = edit.text;
    }
```

Here, `query` is a field on the attached script. Typing, paste, and committed IME input
generate insertion events. Backspace, Delete, and cut generate deletion events.
Replacing selected text queues deletion before insertion. Both events carry
the final field text. Programmatic updates, provisional IME changes, undo, and redo
leave these two action slots quiet.

## Connect a UI Scene to a game

In an entity inspector, add **UI Component**, choose the `.ui` source, and
configure inputs. `.ascn` stores this reference. For code that decodes entities
outside the editor, insert a
`UIComponentRuntimeResource(UIComponentRuntime(resourceRoot: assetsDirectory))`
into the world before updating UI. Named game contexts are registered in
`runtime.contexts`; arbitrary Swift View instances and closures are not Codable.

Resource paths accept `@res://` (relative to the resource root), or paths relative
to the including `.ui`. Resources must stay inside that root. File watchers can
send `UISceneResourceChanged` through the view's event manager. Invalid updates
retain the last working tree and expose a diagnostic on the session.

### Overlays in Play and captured frames

A UI Component with the **Overlay** behaviour is drawn over the scene, inside the
game's own frame. Scene Play, the Run window and isolated scenario runs show it the
same way, so `editor.play.capture`, `render.capture_screenshot` and
`editor.play.run_scenario` frames contain it. The overlay is laid out to the size of
the game view; in a scenario run that is the requested frame size.

Pointer and keyboard input of the game view reaches the overlay. While the pointer
is over an interactive element, scene picking is blocked; code that reads `Input`
directly still receives the events, keys included, so a game that binds keys
should ignore them while an overlay text field has focus. Overlays have no
mouse-cursor or on-screen-keyboard services. A source that cannot be loaded is reported once
in the runtime log under `AdaUI.ViewportOverlay`.

These overlays belong to the game, not to a Studio window, so `ui.get_tree` does
not list them: check them in captured frames. An AdaScript `@view` entry is composed
by the Run window and is not part of captured frames.

A Swift host that renders a game in its own `SceneView` adds
`ViewportUIOverlayPlugin()` after the render plugins to get the same behaviour.
Windowed games that use `DefaultPlugins` already show overlays through `UIPlugin`.

## Explicit exports

Swift modules implement `UIExportProvider`, returning `UINativeViewDescriptor`
and `UINativeModifierDescriptor` values. Signatures declare stable IDs, versions,
parameter types, bindings, actions and content slots. Register the same descriptors
in the game's UICatalog. The editor reads `.ada/ui-exports.json`, builds native
providers using the existing Swift Preview builder, and verifies their compiled
signatures before activating them. Keep export providers outside executable entry
point files.

Swift factories must be compiled into the host on iPadOS. Desktop SwiftPM
projects can build their exports locally; portable AdaScript projects cannot
compile arbitrary Swift sources on iPadOS.

See [the inventory example](https://github.com/AdaEngine/Ada/tree/main/Documentation/Examples/UIScenes) for Grid,
ForEach, a nested ItemCard.ui and an explicitly exported Swift badge. The example
is a SwiftPM library that can be opened in the editor or linked into a game.
